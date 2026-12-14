import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// The App Group shared by the app and the widget.
///
/// Sideloading tools such as Impactor re-sign the app with your Apple ID and give the group
/// a new name, written into the signing profile they put in each bundle
/// (embedded.mobileprovision). That name is tried first; the built-in one from project.yml
/// (the `AppGroupID` Info.plist key) is used when the app was built and signed in Xcode.
/// A group only counts if its folder can really be written to.
enum AppGroup {
    enum Source: String {
        case shared = "in both profiles"
        case profile = "signing profile"
        case builtIn = "built in"
        case none = "none usable"
    }

    static let builtIn = Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String

    /// The app's bundle, from either side: the widget lives in <app>/PlugIns/<widget>.appex.
    static let appBundleURL: URL = {
        let url = Bundle.main.bundleURL
        return url.pathExtension == "appex"
            ? url.deletingLastPathComponent().deletingLastPathComponent()
            : url
    }()

    static let widgetBundleURL = appBundleURL
        .appendingPathComponent("PlugIns/GlassMotionWidget.appex", isDirectory: true)

    /// Groups in this bundle's own profile.
    static let profileGroups = provisionedGroups(in: Bundle.main.bundleURL)

    /// Groups in both the app's and the widget's profiles. Impactor can list more than one
    /// (for example name.TEAMID and name.TEAMID.TEAMID), so both sides take the shortest,
    /// then alphabetical, and end up with the same folder.
    static let sharedGroups: [String] = {
        let widget = Set(provisionedGroups(in: widgetBundleURL))
        return byPreference(provisionedGroups(in: appBundleURL).filter(widget.contains))
    }()

    static let resolved: (identifier: String?, source: Source) = {
        for group in sharedGroups where isUsable(group) { return (group, .shared) }
        for group in byPreference(profileGroups) where isUsable(group) { return (group, .profile) }
        if let builtIn, isUsable(builtIn) { return (builtIn, .builtIn) }
        return (nil, .none)
    }()

    static var identifier: String? { resolved.identifier }

    /// Every other group this bundle may hold media in, from an earlier version that chose
    /// differently.
    static var otherGroups: [String] {
        (profileGroups + [builtIn].compactMap { $0 })
            .filter { $0 != identifier && !$0.contains("*") }
    }

    private static func byPreference(_ groups: [String]) -> [String] {
        groups.filter { !$0.contains("*") }.sorted { ($0.count, $0) < ($1.count, $1) }
    }

    private static func isUsable(_ group: String) -> Bool {
        guard !group.contains("*"),
              let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return false }
        let probe = url.appendingPathComponent(".write-test-\(UUID().uuidString)")
        do {
            try Data().write(to: probe)
            try? FileManager.default.removeItem(at: probe)
            return true
        } catch {
            return false
        }
    }

    /// App Groups listed in a bundle's signing profile. The profile is a signed (CMS)
    /// file with the XML property list inside it as plain text.
    private static func provisionedGroups(in bundle: URL) -> [String] {
        let url = bundle.appendingPathComponent("embedded.mobileprovision")
        guard let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil)
                  as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String]
        else { return [] }
        return groups
    }

    /// What this bundle (app or widget) sees, for the troubleshooting text.
    static var report: String {
        func list(_ groups: [String]) -> String { groups.isEmpty ? "none" : groups.joined(separator: ", ") }
        return [
            "Using: \(identifier ?? "none") (\(resolved.source.rawValue))",
            "App profile: \(list(provisionedGroups(in: appBundleURL)))",
            "Widget profile: \(list(provisionedGroups(in: widgetBundleURL)))",
            "Built in: \(builtIn ?? "none")",
            "Bundle: \(Bundle.main.bundleIdentifier ?? "?")",
        ].joined(separator: "\n")
    }
}

/// One imported GIF, video clip or photo, stored as a folder of PNG frames.
struct MediaItem: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var frameCount: Int
    /// Seconds for one loop of all frames (0 for a still image).
    var duration: TimeInterval
    var pixelWidth: Int
    var pixelHeight: Int
    var createdAt: Date

    var isAnimated: Bool { frameCount > 1 && duration > 0 }
}

enum MediaStoreError: LocalizedError {
    case noFrames
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .noFrames: return "No frames could be read from this file."
        case .writeFailed: return "The frames could not be saved."
        }
    }
}

/// Files live in the App Group container so the widget can read what the app saved:
/// Media/<uuid>/item.json and Media/<uuid>/frame_000.png, frame_001.png, ...
enum MediaStore {
    static var groupContainerURL: URL? {
        AppGroup.identifier.flatMap {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
    }

    /// False when no App Group can be written to; the app shows a warning then,
    /// because the widget would not see anything.
    static var isAppGroupAvailable: Bool { groupContainerURL != nil }

    // MARK: Moving media between groups

    /// Moves media saved under another App Group (by an earlier version that picked a
    /// different one) into the group in use now. Returns how many items moved.
    @discardableResult
    static func adoptMediaFromOtherGroups() -> Int {
        guard groupContainerURL != nil else { return 0 }
        let fm = FileManager.default
        var moved = 0
        for group in AppGroup.otherGroups {
            guard let container = fm.containerURL(forSecurityApplicationGroupIdentifier: group) else { continue }
            let oldRoot = container.appendingPathComponent("Media", isDirectory: true)
            guard oldRoot.standardizedFileURL != rootURL.standardizedFileURL,
                  let folders = try? fm.contentsOfDirectory(at: oldRoot, includingPropertiesForKeys: nil)
            else { continue }
            for folder in folders where UUID(uuidString: folder.lastPathComponent) != nil {
                let destination = rootURL.appendingPathComponent(folder.lastPathComponent, isDirectory: true)
                guard !fm.fileExists(atPath: destination.path) else { continue }
                do {
                    try fm.moveItem(at: folder, to: destination)
                    moved += 1
                } catch {
                    if (try? fm.copyItem(at: folder, to: destination)) != nil {
                        try? fm.removeItem(at: folder)
                        moved += 1
                    }
                }
            }
        }
        return moved
    }

    // MARK: Connection check

    /// The app and the widget each leave a note in the shared folder. If one can read the
    /// other's note, they share the folder, and the widget can see the media.
    static func leaveNote(from side: String) {
        let text = "\(Date().timeIntervalSince1970)\n\(AppGroup.report)"
        try? text.write(to: rootURL.appendingPathComponent("seen-\(side).txt"), atomically: true, encoding: .utf8)
    }

    /// When the other side last left its note here, or nil if it never did.
    static func noteDate(from side: String) -> Date? {
        guard let text = try? String(contentsOf: rootURL.appendingPathComponent("seen-\(side).txt"), encoding: .utf8),
              let first = text.split(separator: "\n").first,
              let seconds = Double(first) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    static var rootURL: URL {
        let base = groupContainerURL
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Media", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func folderURL(for id: UUID) -> URL {
        rootURL.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    static func frameURL(for id: UUID, index: Int) -> URL {
        folderURL(for: id).appendingPathComponent(String(format: "frame_%03d.png", index))
    }

    private static func metadataURL(for id: UUID) -> URL {
        folderURL(for: id).appendingPathComponent("item.json")
    }

    // MARK: Reading

    static func allItems() -> [MediaItem] {
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: rootURL, includingPropertiesForKeys: nil)) ?? []
        return folders
            .compactMap { UUID(uuidString: $0.lastPathComponent) }
            .compactMap { item(id: $0) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    static func item(id: UUID) -> MediaItem? {
        guard let data = try? Data(contentsOf: metadataURL(for: id)) else { return nil }
        return try? JSONDecoder().decode(MediaItem.self, from: data)
    }

    /// The frames, decoded now, with their long side at most `maxPixelSide` (as saved when
    /// nil).
    static func loadFrames(for item: MediaItem, maxPixelSide: Int? = nil) -> [UIImage] {
        (0..<item.frameCount).compactMap {
            ImageLoading.decode(frameURL(for: item.id, index: $0), maxPixelSide: maxPixelSide)
        }
    }

    /// The long side, in pixels, that a picture needs to fill `size` points: no bigger,
    /// since every extra pixel is memory and drawing work.
    static func pixelSide(for item: MediaItem, filling size: CGSize) -> Int {
        guard item.pixelWidth > 0, item.pixelHeight > 0, size.width > 0, size.height > 0 else { return 600 }
        let w = CGFloat(item.pixelWidth), h = CGFloat(item.pixelHeight)
        let cover = max(size.width / w, size.height / h)
        return Int((max(w, h) * cover * ImageLoading.screenScale).rounded(.up))
    }

    /// Frames for a widget showing these items at `size`: each filling it at most, all
    /// together within `budget` decoded pixels (4 bytes each; the same as one item's import
    /// budget in FrameExtractor), so the widget stays under its memory limit even with a
    /// second and third photo. Later items (the second and third photos) give way first.
    static func widgetFrames(for items: [MediaItem], size: CGSize, budget: Double = 4_500_000) -> [[UIImage]] {
        var sides = items.map { pixelSide(for: $0, filling: size) }
        func pixels(_ index: Int) -> Double {
            let item = items[index]
            let long = Double(max(item.pixelWidth, item.pixelHeight, 1))
            let k = min(1, Double(sides[index]) / long)
            return Double(item.pixelWidth) * Double(item.pixelHeight) * k * k * Double(max(1, item.frameCount))
        }
        var total = items.indices.reduce(0) { $0 + pixels($1) }
        // The extra photos first, down to half; then everything evenly.
        for index in items.indices.dropFirst().reversed() where total > budget {
            let before = pixels(index)
            sides[index] = max(160, sides[index] / 2)
            total += pixels(index) - before
        }
        if total > budget {
            let k = (budget / total).squareRoot()
            sides = sides.map { max(120, Int(Double($0) * k)) }
        }
        return items.indices.map { loadFrames(for: items[$0], maxPixelSide: sides[$0]) }
    }

    // MARK: Writing

    @discardableResult
    static func save(frames: [CGImage], duration: TimeInterval, name: String) throws -> MediaItem {
        guard let first = frames.first else { throw MediaStoreError.noFrames }
        let id = UUID()
        let folder = folderURL(for: id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            for (index, frame) in frames.enumerated() {
                try writePNG(frame, to: frameURL(for: id, index: index))
            }
            let item = MediaItem(
                id: id,
                name: name,
                frameCount: frames.count,
                duration: frames.count > 1 ? duration : 0,
                pixelWidth: first.width,
                pixelHeight: first.height,
                createdAt: Date()
            )
            // Written last: a folder without item.json (an interrupted import) is ignored.
            try write(item)
            return item
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    static func rename(_ item: MediaItem, to name: String) throws {
        var renamed = item
        renamed.name = name
        try write(renamed)
    }

    static func delete(_ item: MediaItem) {
        try? FileManager.default.removeItem(at: folderURL(for: item.id))
    }

    private static func write(_ item: MediaItem) throws {
        let data = try JSONEncoder().encode(item)
        try data.write(to: metadataURL(for: item.id), options: .atomic)
    }

    private static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw MediaStoreError.writeFailed }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw MediaStoreError.writeFailed }
    }
}
