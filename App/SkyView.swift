import CoreLocation
import SwiftUI
import WidgetKit

/// Follows the phone's location while the Sky tab is open, saves it for the widget, and
/// refreshes the widget after a move of more than 2 km.
@MainActor
final class LocationModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var observer: Observer? = SkyStore.savedObserver()
    @Published var authorization: CLAuthorizationStatus

    private let manager = CLLocationManager()
    private var lastWidgetReload: CLLocation?

    override init() {
        authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.distanceFilter = 500
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: manager.startUpdatingLocation()
        default: break
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            self.authorization = manager.authorizationStatus
            if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
                manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            let observer = Observer(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
            self.observer = observer
            SkyStore.save(observer)
            if self.lastWidgetReload.map({ $0.distance(from: location) > 2000 }) ?? true {
                self.lastWidgetReload = location
                WidgetCenter.shared.reloadTimelines(ofKind: "GlassMotionWidget")
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

struct SkyView: View {
    @StateObject private var location = LocationModel()
    @State private var satellites: [TLE] = SkyStore.cachedSatellites()
    @State private var showLabels = true

    var body: some View {
        NavigationStack {
            Group {
                if let observer = location.observer {
                    map(for: observer)
                } else {
                    askForLocation
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Sky")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showLabels.toggle()
                    } label: {
                        Image(systemName: showLabels ? "tag.fill" : "tag")
                    }
                    .accessibilityLabel(showLabels ? "Hide labels" : "Show labels")
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { location.start() }
        .onDisappear { location.stop() }
        .task {
            satellites = await SkyStore.refreshSatellitesIfNeeded()
            WidgetCenter.shared.reloadTimelines(ofKind: "GlassMotionWidget")
        }
    }

    private func map(for observer: Observer) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Only the map and the list redraw every 20 seconds.
                TimelineView(.periodic(from: .now, by: 20)) { context in
                    let scene = SkyScene.make(date: context.date, observer: observer, satellites: satellites)
                    VStack(alignment: .leading, spacing: 16) {
                        SkyMapImage(scene: scene, showLabels: showLabels)
                            .aspectRatio(1.35, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        upNow(scene)
                    }
                }

                NavigationLink {
                    SkyWidgetDesigner(observer: observer, satellites: satellites)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "square.grid.2x2.fill")
                            .font(.title3)
                            .frame(width: 40, height: 40)
                            .background(.tint.opacity(0.2), in: RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Map Widget").font(.headline)
                            Text("Choose Color or Glass, preview it and add it to your Home Screen")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)

                legend
                Text(String(format: "Your location: %.2f°, %.2f° (stays on this phone)",
                            observer.latitude, observer.longitude))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if satellites.isEmpty {
                    Text("Satellite orbits download from CelesTrak when you're online.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
    }

    private func upNow(_ scene: SkyScene) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Above you now").font(.headline)
            let visible = scene.visibleMarkers
            if visible.isEmpty {
                Text("Nothing on the list is above the horizon right now.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(visible, id: \.name) { marker in
                HStack {
                    Text(marker.name)
                    Spacer()
                    Text(marker.position.description).foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            legendRow(SkyPainter.gold, "Planets: path over the next 24 hours")
            legendRow(SkyPainter.sunColor, "Sun")
            legendRow(SkyPainter.moonColor, "Moon")
            legendRow(SkyPainter.satelliteColor, "ISS, Hubble, Tiangong: the next orbit")
            legendRow(SkyPainter.telescopeColor, "JWST, near the point opposite the Sun (approximate)")
            legendRow(.white.opacity(0.4), "Brightest stars' daily circles")
            Text("Center: straight overhead. Edge circle: the horizon. Dim parts are below it.")
                .padding(.top, 2)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func legendRow(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text)
        }
    }

    private var askForLocation: some View {
        VStack(spacing: 14) {
            Image(systemName: "location.circle")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("See the sky above you").font(.headline)
            Text("GlassMotion uses your location to draw the planets, Moon, space stations and telescopes from where you are. It stays on your phone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if location.authorization == .denied || location.authorization == .restricted {
                Text("Location is off for GlassMotion. Turn it on in Settings > Privacy & Security > Location Services.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            } else {
                Button("Use My Location") { location.start() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
