import CoreLocation
import SwiftUI
import WidgetKit

struct SkyEntry: TimelineEntry {
    let date: Date
    let scene: SkyScene?
    var look: WidgetLook = .color
    var showLabels = true
    var color: ThemeColor = .original
    var font: ThemeFont = .original
}

/// The sky map's timeline: a fresh scene every 15 minutes for an hour.
enum SkyTimeline {
    /// Entries this far apart: planets barely move, and the satellite paths are drawn
    /// whole, so their dots stepping every 15 minutes is fine. (Fewer entries: less for the
    /// widget to draw ahead, which it shares the memory for with the other widgets.)
    private static let step: TimeInterval = 900
    /// Ask for a new timeline this often. iOS may stretch it. The entries cover it all, so
    /// the map keeps moving in between without waking the widget.
    static let refresh: TimeInterval = 60 * 60
    /// A location fix is only asked for when the saved one is older than this: the sky
    /// barely changes over a few miles, and asking costs battery. (The app saves a fresh one
    /// whenever the Sky tab is open.)
    static let locationMaxAge: TimeInterval = 3 * 3600

    static func placeholder() -> SkyEntry {
        SkyEntry(date: .now, scene: SkyScene.make(date: .now, observer: Observer(latitude: 40, longitude: -74), satellites: []))
    }

    static func snapshot(_ settings: SkyWidgetSettings, color: ThemeColor, font: ThemeFont) -> SkyEntry {
        let observer = SkyStore.savedObserver() ?? Observer(latitude: 40, longitude: -74)
        return SkyEntry(date: .now,
                        scene: SkyScene.make(date: .now, observer: observer, satellites: SkyStore.cachedSatellites()),
                        look: settings.glass ? .glass : .color, showLabels: settings.showLabels, color: color, font: font)
    }

    static func entries(_ settings: SkyWidgetSettings, color: ThemeColor, font: ThemeFont) async -> [SkyEntry] {
        // The location and the orbits side by side, each with a short timeout: iOS stops a
        // widget that takes too long, and it's left blank.
        let needsFix = (SkyStore.savedLocationAge() ?? .infinity) > locationMaxAge
        async let located = locate(needsFix)
        async let orbits = SkyStore.refreshSatellitesIfNeeded()
        let fresh = await located
        if let fresh { SkyStore.save(fresh) }
        let observer = fresh ?? SkyStore.savedObserver()
        let satellites = await orbits
        let now = Date()
        let count = Int(refresh / step) + 1
        return (0..<count).map { index -> SkyEntry in
            let date = now.addingTimeInterval(Double(index) * step)
            return SkyEntry(date: date,
                            scene: observer.map { SkyScene.make(date: date, observer: $0, satellites: satellites) },
                            look: settings.glass ? .glass : .color, showLabels: settings.showLabels, color: color, font: font)
        }
    }
}

extension SkyTimeline {
    @MainActor
    static func locate(_ needed: Bool) async -> Observer? {
        needed ? await WidgetLocation().current(timeout: 5) : nil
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
                            glass: entry.look == .glass, color: entry.color, font: entry.font)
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
