import Foundation

/// Location and satellite orbits for the sky map, kept in the App Group so the app and
/// the widget share them. The location never leaves the phone: the only network request
/// is for public orbit data from CelesTrak, which doesn't include it.
enum SkyStore {
    /// Satellites drawn on the map, by NORAD catalog number.
    static let satellites: [(name: String, catalogNumber: Int)] = [
        ("ISS", 25544),
        ("Hubble", 20580),
        ("Tiangong", 48274),
    ]

    /// CelesTrak asks clients not to download the same data more often than every two
    /// hours; orbits stay good for a few days.
    static let satelliteMaxAge: TimeInterval = 12 * 3600

    private static var folder: URL { MediaStore.rootURL.deletingLastPathComponent() }
    private static var locationURL: URL { folder.appendingPathComponent("sky-location.json") }
    private static var satellitesURL: URL { folder.appendingPathComponent("sky-satellites.json") }

    // MARK: Location

    private struct SavedLocation: Codable {
        var observer: Observer
        var date: Date
    }

    static func save(_ observer: Observer) {
        let saved = SavedLocation(observer: observer, date: Date())
        if let data = try? JSONEncoder().encode(saved) {
            try? data.write(to: locationURL, options: .atomic)
        }
    }

    /// How long ago the saved location was found, or nil when there is none.
    static func savedLocationAge() -> TimeInterval? {
        guard let data = try? Data(contentsOf: locationURL),
              let saved = try? JSONDecoder().decode(SavedLocation.self, from: data) else { return nil }
        return Date().timeIntervalSince(saved.date)
    }

    static func savedObserver() -> Observer? {
        guard let data = try? Data(contentsOf: locationURL) else { return nil }
        return (try? JSONDecoder().decode(SavedLocation.self, from: data))?.observer
    }

    // MARK: Satellites

    private struct SavedSatellites: Codable {
        var tles: [TLE]
        var fetched: Date
    }

    static func cachedSatellites() -> [TLE] {
        loadSatellites()?.tles ?? []
    }

    private static func loadSatellites() -> SavedSatellites? {
        guard let data = try? Data(contentsOf: satellitesURL) else { return nil }
        return try? JSONDecoder().decode(SavedSatellites.self, from: data)
    }

    /// Fresh orbits when the saved ones are older than `satelliteMaxAge`; the saved ones
    /// when the download fails (no internet, for example).
    static func refreshSatellitesIfNeeded() async -> [TLE] {
        let saved = loadSatellites()
        if let saved, Date().timeIntervalSince(saved.fetched) < satelliteMaxAge, !saved.tles.isEmpty {
            return saved.tles
        }
        var fresh: [TLE] = []
        for satellite in satellites {
            if let tle = await download(name: satellite.name, catalogNumber: satellite.catalogNumber) {
                fresh.append(tle)
            }
        }
        guard !fresh.isEmpty else { return saved?.tles ?? [] }
        if let data = try? JSONEncoder().encode(SavedSatellites(tles: fresh, fetched: Date())) {
            try? data.write(to: satellitesURL, options: .atomic)
        }
        return fresh
    }

    private static func download(name: String, catalogNumber: Int) async -> TLE? {
        guard let url = URL(string: "https://celestrak.org/NORAD/elements/gp.php?CATNR=\(catalogNumber)&FORMAT=TLE")
        else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8)
        else { return nil }
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let line1 = lines.first(where: { $0.hasPrefix("1 ") }),
              let line2 = lines.first(where: { $0.hasPrefix("2 ") }),
              line1.count >= 63, line2.count >= 63
        else { return nil }
        return TLE(name: name, line1: line1, line2: line2)
    }
}
