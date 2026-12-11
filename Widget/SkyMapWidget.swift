import CoreLocation
import SwiftUI
import WidgetKit

struct SkyMapWidget: Widget {
    let kind = "SkyMapWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SkyWidgetIntent.self, provider: SkyProvider()) { entry in
            SkyWidgetView(entry: entry)
        }
        .configurationDisplayName("Sky Above You")
        .description("Planets, the Moon, the ISS, Hubble and more over where you are, with their paths.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

struct SkyEntry: TimelineEntry {
    let date: Date
    let scene: SkyScene?
    var look: WidgetLook = .color
    var showLabels = true
}

struct SkyProvider: AppIntentTimelineProvider {
    /// Entries this far apart: planets barely move, and the satellite paths are drawn
    /// whole, so their dots stepping every 10 minutes is fine.
    private let step: TimeInterval = 600
    /// Ask for a new timeline (with a fresh location) this often. iOS may stretch it.
    private let refresh: TimeInterval = 30 * 60

    func placeholder(in context: Context) -> SkyEntry {
        SkyEntry(date: .now, scene: SkyScene.make(date: .now, observer: Observer(latitude: 40, longitude: -74), satellites: []))
    }

    func snapshot(for configuration: SkyWidgetIntent, in context: Context) async -> SkyEntry {
        let observer = SkyStore.savedObserver() ?? Observer(latitude: 40, longitude: -74)
        let settings = configuration.resolved
        return SkyEntry(date: .now,
                        scene: SkyScene.make(date: .now, observer: observer, satellites: SkyStore.cachedSatellites()),
                        look: settings.glass ? .glass : .color, showLabels: settings.showLabels)
    }

    func timeline(for configuration: SkyWidgetIntent, in context: Context) async -> Timeline<SkyEntry> {
        let fresh = await WidgetLocation().current()
        if let fresh { SkyStore.save(fresh) }
        let observer = fresh ?? SkyStore.savedObserver()
        let satellites = await SkyStore.refreshSatellitesIfNeeded()
        let settings = configuration.resolved
        let now = Date()
        let count = Int(refresh / step) + 1
        let entries = (0..<count).map { index -> SkyEntry in
            let date = now.addingTimeInterval(Double(index) * step)
            return SkyEntry(date: date,
                            scene: observer.map { SkyScene.make(date: date, observer: $0, satellites: satellites) },
                            look: settings.glass ? .glass : .color, showLabels: settings.showLabels)
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(refresh)))
    }
}

/// One location fix for the widget. Works when the app has location permission and the
/// widget is allowed to use it (NSWidgetWantsLocation); otherwise the location the app
/// saved last is used.
@MainActor
final class WidgetLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    func current(timeout: TimeInterval = 10) async -> Observer? {
        guard manager.isAuthorizedForWidgetUpdates else { return nil }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        let location: CLLocation? = await withCheckedContinuation { continuation in
            self.continuation = continuation
            manager.requestLocation()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                self.finish(nil)
            }
        }
        return location.map { Observer(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) }
    }

    private func finish(_ location: CLLocation?) {
        continuation?.resume(returning: location)
        continuation = nil
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in self.finish(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }
}

struct SkyWidgetView: View {
    let entry: SkyEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let scene = entry.scene {
                SkyMapImage(scene: scene,
                            showLabels: entry.showLabels && family != .systemSmall,
                            glass: entry.look == .glass)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "location.circle")
                        .font(.title2)
                    Text("Open GlassMotion > Sky and allow location")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                }
                .padding()
            }
        }
        .containerBackground(for: .widget) {
            // Removed by iOS on a Clear or Tinted Home Screen. On the Default one the
            // Glass style gets a soft gray gradient instead of black.
            if entry.look == .glass {
                LinearGradient(colors: [Color(white: 0.16), Color(white: 0.06)], startPoint: .top, endPoint: .bottom)
            } else {
                Color.black
            }
        }
    }
}
