import CoreLocation
import MapKit
import UIKit
import WidgetKit

/// Souvenirs from places you go. iOS tells the app when you've spent a while somewhere
/// (visit monitoring: low power, no constant tracking, and it wakes the app in the
/// background when needed). When a visit is over, Apple Maps says what kind of place it
/// was, and the companion brings back something from it. Where you went stays on the
/// phone: only the kind of place, and the city's name for postcards, are kept.
@MainActor
final class CompanionVisits: NSObject, CLLocationManagerDelegate {
    static let shared = CompanionVisits()

    private let manager = CLLocationManager()
    /// Called when the permission or the souvenirs change, for the Companion tab.
    var onChange: (() -> Void)?

    var authorization: CLAuthorizationStatus { manager.authorizationStatus }

    private override init() {
        super.init()
        manager.delegate = self
    }

    /// At launch, also when iOS wakes the app for a visit: keep listening when it's on.
    func startIfEnabled() {
        if CompanionStore.load().souvenirsOn == true, manager.authorizationStatus == .authorizedAlways {
            manager.startMonitoringVisits()
        }
    }

    /// Turns souvenirs on. iOS asks "While Using" first, then offers "Always".
    func enable() {
        CompanionStore.update(reload: false) { $0.souvenirsOn = true }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse: manager.requestAlwaysAuthorization()
        case .authorizedAlways: manager.startMonitoringVisits()
        default: break
        }
        onChange?()
    }

    func disable() {
        CompanionStore.update(reload: false) { $0.souvenirsOn = false }
        manager.stopMonitoringVisits()
        onChange?()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let on = CompanionStore.load().souvenirsOn == true
            switch self.manager.authorizationStatus {
            case .authorizedWhenInUse where on: self.manager.requestAlwaysAuthorization()
            case .authorizedAlways where on: self.manager.startMonitoringVisits()
            default: break
            }
            self.onChange?()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        let coordinate = visit.coordinate
        let arrival = visit.arrivalDate, departure = visit.departureDate
        Task { @MainActor in await self.handle(coordinate, arrival: arrival, departure: departure) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    /// A finished visit of 10 minutes or more.
    private func handle(_ coordinate: CLLocationCoordinate2D, arrival: Date, departure: Date) async {
        guard CompanionStore.load().souvenirsOn == true,
              arrival != .distantPast, departure != .distantFuture,
              departure.timeIntervalSince(arrival) >= 10 * 60 else { return }
        // A few seconds in the background to look the place up.
        let task = UIApplication.shared.beginBackgroundTask(withName: "Companion souvenir")
        defer { UIApplication.shared.endBackgroundTask(task) }
        async let city = Self.city(at: coordinate)
        async let kind = Self.kind(near: coordinate)
        let (foundCity, foundKind) = await (city, kind)
        var added = false
        CompanionStore.update(reload: false) { state in
            added = CompanionSouvenirs.record(&state, city: foundCity, place: foundKind, at: departure)
        }
        if added {
            WidgetCenter.shared.reloadTimelines(ofKind: "GlassMotionWidget")
            onChange?()
        }
    }

    private static func city(at coordinate: CLLocationCoordinate2D) async -> String? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return try? await CLGeocoder().reverseGeocodeLocation(location).first?.locality
    }

    /// The kind of place nearest the visit that has a souvenir.
    private static func kind(near coordinate: CLLocationCoordinate2D) async -> CompanionPlaceKind? {
        let request = MKLocalPointsOfInterestRequest(center: coordinate, radius: 80)
        guard let response = try? await MKLocalSearch(request: request).start() else { return nil }
        let here = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let nearest = response.mapItems.compactMap { item -> (CompanionPlaceKind, CLLocationDistance)? in
            guard let category = item.pointOfInterestCategory, let kind = CompanionPlaceKind(category),
                  let location = Self.location(of: item) else { return nil }
            return (kind, location.distance(from: here))
        }
        return nearest.min { $0.1 < $1.1 }?.0
    }

    private static func location(of item: MKMapItem) -> CLLocation? {
        item.placemark.location
    }
}

extension CompanionPlaceKind {
    init?(_ category: MKPointOfInterestCategory) {
        switch category {
        case .cafe, .bakery: self = .cafe
        case .park: self = .park
        case .nationalPark, .campground: self = .nature
        case .beach, .marina: self = .beach
        case .library, .university, .school: self = .library
        case .museum: self = .museum
        case .restaurant, .foodMarket, .brewery, .winery: self = .restaurant
        case .fitnessCenter: self = .gym
        case .theater, .movieTheater, .nightlife, .stadium: self = .show
        case .store: self = .shops
        case .airport: self = .airport
        default: return nil
        }
    }
}
