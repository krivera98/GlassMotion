import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// The App Group shared by the app and the widget.
///
/// Built with Xcode, it is APP_GROUP_ID from project.yml (the `AppGroupID` Info.plist key).
/// Sideloading tools such as Impactor re-sign the app with your Apple ID and usually give
/// the group a new name, so when the built-in name doesn't work, the name is read from the
/// provisioning profile the tool put in the app (embedded.mobileprovision).
enum AppGroup {
    static let identifier: String = {
        let builtIn = Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String
        let candidates = [builtIn].compactMap { $0 } + provisionedGroups()
        return candidates.first(where: isUsable) ?? builtIn ?? "group.com.example.glassmotion"
    }()

    private static func isUsable(_ group: String) -> Bool {
        !group.contains("*")
            && FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
    }

    /// App Groups listed in this bundle's signing profile. The profile is a signed
    /// (CMS) file with the XML property list inside it as plain text.
    private static func provisionedGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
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
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier)
    }

    /// False when the App Group entitlement is missing; the app shows a warning then,
    /// because the widget would not see anything.
    static var isAppGroupAvailable: Bool { groupContainerURL != nil }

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

    static func loadFrames(for item: MediaItem) -> [UIImage] {
        (0..<item.frameCount).compactMap {
            UIImage(contentsOfFile: frameURL(for: item.id, index: $0).path)
        }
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
