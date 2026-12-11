import Foundation

/// How the Sky Above You widget looks, as chosen in the app's map widget designer. Saved in
/// the App Group; the widget uses it unless Edit Widget overrides it.
struct SkyWidgetSettings: Codable, Equatable {
    var glass = false
    var showLabels = true

    private static var url: URL {
        MediaStore.rootURL.deletingLastPathComponent().appendingPathComponent("sky-widget.json")
    }

    static func load() -> SkyWidgetSettings {
        guard let data = try? Data(contentsOf: url),
              let settings = try? JSONDecoder().decode(SkyWidgetSettings.self, from: data)
        else { return SkyWidgetSettings() }
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            try? data.write(to: Self.url, options: .atomic)
        }
    }
}
