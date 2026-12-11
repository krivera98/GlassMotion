import Foundation

/// A place on Earth, in degrees (east longitude positive).
struct Observer: Codable, Equatable {
    var latitude: Double
    var longitude: Double
}

/// A direction in the sky: altitude above the horizon and azimuth from north toward east,
/// both in degrees.
struct Horizontal {
    var altitude: Double
    var azimuth: Double
}

/// Sun, Moon and planet positions from Paul Schlyter's orbital elements ("How to compute
/// planetary positions"), with his perturbation terms for the Moon, Jupiter, Saturn and
/// Uranus. Checked against astropy for 2025-2030: within 0.05 degrees.
enum Astronomy {
    enum Body: String, CaseIterable {
        case sun, moon, mercury, venus, mars, jupiter, saturn, uranus, neptune

        var displayName: String { rawValue.capitalized }
    }

    // MARK: Time

    static func julianDay(_ date: Date) -> Double {
        date.timeIntervalSince1970 / 86400 + 2440587.5
    }

    /// Greenwich mean sidereal time, degrees.
    static func gmst(_ date: Date) -> Double {
        rev(280.46061837 + 360.98564736629 * (julianDay(date) - 2451545))
    }

    // MARK: Helpers

    static func rev(_ x: Double) -> Double {
        let r = x.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    static func rad(_ degrees: Double) -> Double { degrees * .pi / 180 }
    static func deg(_ radians: Double) -> Double { radians * 180 / .pi }

    static func kepler(_ meanAnomaly: Double, _ e: Double) -> Double {
        var E = meanAnomaly + e * sin(meanAnomaly) * (1 + e * cos(meanAnomaly))
        for _ in 0..<10 {
            E -= (E - e * sin(E) - meanAnomaly) / (1 - e * cos(E))
        }
        return E
    }

    // MARK: Orbits

    private struct Elements {
        var N, i, w, a, e, M: Double  // degrees; a in AU (Earth radii for the Moon)
    }

    private static func elements(_ body: Body, _ d: Double) -> Elements {
        switch body {
        case .sun:
            return Elements(N: 0, i: 0, w: 282.9404 + 4.70935e-5 * d, a: 1,
                            e: 0.016709 - 1.151e-9 * d, M: 356.0470 + 0.9856002585 * d)
        case .moon:
            return Elements(N: 125.1228 - 0.0529538083 * d, i: 5.1454, w: 318.0634 + 0.1643573223 * d,
                            a: 60.2666, e: 0.054900, M: 115.3654 + 13.0649929509 * d)
        case .mercury:
            return Elements(N: 48.3313 + 3.24587e-5 * d, i: 7.0047 + 5.00e-8 * d, w: 29.1241 + 1.01444e-5 * d,
                            a: 0.387098, e: 0.205635 + 5.59e-10 * d, M: 168.6562 + 4.0923344368 * d)
        case .venus:
            return Elements(N: 76.6799 + 2.46590e-5 * d, i: 3.3946 + 2.75e-8 * d, w: 54.8910 + 1.38374e-5 * d,
                            a: 0.723330, e: 0.006773 - 1.302e-9 * d, M: 48.0052 + 1.6021302244 * d)
        case .mars:
            return Elements(N: 49.5574 + 2.11081e-5 * d, i: 1.8497 - 1.78e-8 * d, w: 286.5016 + 2.92961e-5 * d,
                            a: 1.523688, e: 0.093405 + 2.516e-9 * d, M: 18.6021 + 0.5240207766 * d)
        case .jupiter:
            return Elements(N: 100.4542 + 2.76854e-5 * d, i: 1.3030 - 1.557e-7 * d, w: 273.8777 + 1.64505e-5 * d,
                            a: 5.20256, e: 0.048498 + 4.469e-9 * d, M: 19.8950 + 0.0830853001 * d)
        case .saturn:
            return Elements(N: 113.6634 + 2.38980e-5 * d, i: 2.4886 - 1.081e-7 * d, w: 339.3939 + 2.97661e-5 * d,
                            a: 9.55475, e: 0.055546 - 9.499e-9 * d, M: 316.9670 + 0.0334442282 * d)
        case .uranus:
            return Elements(N: 74.0005 + 1.3978e-5 * d, i: 0.7733 + 1.9e-8 * d, w: 96.6612 + 3.0565e-5 * d,
                            a: 19.18171 - 1.55e-8 * d, e: 0.047318 + 7.45e-9 * d, M: 142.5905 + 0.011725806 * d)
        case .neptune:
            return Elements(N: 131.7806 + 3.0173e-5 * d, i: 1.7700 - 2.55e-7 * d, w: 272.8461 - 6.027e-6 * d,
                            a: 30.05826 + 3.313e-8 * d, e: 0.008606 + 2.15e-9 * d, M: 260.2471 + 0.005995147 * d)
        }
    }

    private static func position(_ el: Elements) -> SIMD3<Double> {
        let N = rad(el.N), i = rad(el.i), w = rad(el.w), M = rad(rev(el.M))
        let E = kepler(M, el.e)
        let xv = el.a * (cos(E) - el.e)
        let yv = el.a * (1 - el.e * el.e).squareRoot() * sin(E)
        let v = atan2(yv, xv), r = hypot(xv, yv)
        return SIMD3(
            r * (cos(N) * cos(v + w) - sin(N) * sin(v + w) * cos(i)),
            r * (sin(N) * cos(v + w) + cos(N) * sin(v + w) * cos(i)),
            r * sin(v + w) * sin(i)
        )
    }

    /// (longitude, latitude, distance) in degrees.
    private static func spherical(_ p: SIMD3<Double>) -> (Double, Double, Double) {
        (deg(atan2(p.y, p.x)), deg(atan2(p.z, hypot(p.x, p.y))), (p * p).sum().squareRoot())
    }

    private static func cartesian(_ lon: Double, _ lat: Double, _ r: Double) -> SIMD3<Double> {
        let lo = rad(lon), la = rad(lat)
        return SIMD3(r * cos(la) * cos(lo), r * cos(la) * sin(lo), r * sin(la))
    }

    /// Geocentric right ascension and declination of date (degrees) and distance
    /// (AU; Earth radii for the Moon).
    static func equatorial(_ body: Body, at date: Date) -> (ra: Double, dec: Double, distance: Double) {
        let d = julianDay(date) - 2451543.5
        let sunElements = elements(.sun, d)
        let sun = position(sunElements)
        var p: SIMD3<Double>

        switch body {
        case .sun:
            p = sun
        case .moon:
            let moon = elements(.moon, d)
            var (lon, lat, r) = spherical(position(moon))
            let Ms = rad(rev(sunElements.M)), Mm = rad(rev(moon.M))
            let Ls = rev(sunElements.M + sunElements.w), Lm = rev(moon.M + moon.w + moon.N)
            let D = rad(Lm - Ls), F = rad(Lm - moon.N)
            lon += -1.274 * sin(Mm - 2 * D) + 0.658 * sin(2 * D) - 0.186 * sin(Ms)
                - 0.059 * sin(2 * Mm - 2 * D) - 0.057 * sin(Mm - 2 * D + Ms) + 0.053 * sin(Mm + 2 * D)
                + 0.046 * sin(2 * D - Ms) + 0.041 * sin(Mm - Ms) - 0.035 * sin(D) - 0.031 * sin(Mm + Ms)
                - 0.015 * sin(2 * F - 2 * D) + 0.011 * sin(Mm - 4 * D)
            lat += -0.173 * sin(F - 2 * D) - 0.055 * sin(Mm - F - 2 * D) - 0.046 * sin(Mm + F - 2 * D)
                + 0.033 * sin(F + 2 * D) + 0.017 * sin(2 * Mm + F)
            r += -0.58 * cos(Mm - 2 * D) - 0.46 * cos(2 * D)
            p = cartesian(lon, lat, r)
        default:
            p = position(elements(body, d))
            if body == .jupiter || body == .saturn || body == .uranus {
                let Mj = rad(rev(elements(.jupiter, d).M))
                let Ms = rad(rev(elements(.saturn, d).M))
                let Mu = rad(rev(elements(.uranus, d).M))
                var (lon, lat, r) = spherical(p)
                switch body {
                case .jupiter:
                    lon += -0.332 * sin(2 * Mj - 5 * Ms - rad(67.6)) - 0.056 * sin(2 * Mj - 2 * Ms + rad(21))
                        + 0.042 * sin(3 * Mj - 5 * Ms + rad(21)) - 0.036 * sin(Mj - 2 * Ms)
                        + 0.022 * cos(Mj - Ms) + 0.023 * sin(2 * Mj - 3 * Ms + rad(52))
                        - 0.016 * sin(Mj - 5 * Ms - rad(69))
                case .saturn:
                    lon += 0.812 * sin(2 * Mj - 5 * Ms - rad(67.6)) - 0.229 * cos(2 * Mj - 4 * Ms - rad(2))
                        + 0.119 * sin(Mj - 2 * Ms - rad(3)) + 0.046 * sin(2 * Mj - 6 * Ms - rad(69))
                        + 0.014 * sin(Mj - 3 * Ms + rad(32))
                    lat += -0.020 * cos(2 * Mj - 4 * Ms - rad(2)) + 0.018 * sin(2 * Mj - 6 * Ms - rad(49))
                default:
                    lon += 0.040 * sin(Ms - 2 * Mu + rad(6)) + 0.035 * sin(Ms - 3 * Mu + rad(33))
                        - 0.015 * sin(Mj - Mu + rad(20))
                }
                p = cartesian(lon, lat, r)
            }
            p += sun  // heliocentric to geocentric
        }

        let ecl = rad(23.4393 - 3.563e-7 * d)
        let q = SIMD3(p.x, p.y * cos(ecl) - p.z * sin(ecl), p.y * sin(ecl) + p.z * cos(ecl))
        let (ra, dec, r) = spherical(q)
        return (rev(ra), dec, r)
    }

    // MARK: Sky directions

    /// Altitude and azimuth of a right ascension / declination (degrees, of date).
    static func horizontal(ra: Double, dec: Double, observer: Observer, siderealTime: Double) -> Horizontal {
        let H = rad(siderealTime + observer.longitude - ra)
        let d = rad(dec), lat = rad(observer.latitude)
        let alt = asin(sin(lat) * sin(d) + cos(lat) * cos(d) * cos(H))
        let az = atan2(-sin(H) * cos(d), cos(lat) * sin(d) - sin(lat) * cos(d) * cos(H))
        return Horizontal(altitude: deg(alt), azimuth: rev(deg(az)))
    }

    static func horizontal(_ body: Body, observer: Observer, date: Date) -> Horizontal {
        let eq = equatorial(body, at: date)
        var h = horizontal(ra: eq.ra, dec: eq.dec, observer: observer, siderealTime: gmst(date))
        if body == .moon {  // the Moon is close enough to shift by up to 1 degree (parallax)
            h.altitude -= deg(asin(1 / eq.distance)) * cos(rad(h.altitude))
        }
        return h
    }

    /// J2000 star coordinates moved to the given date (precession), degrees.
    static func precessed(ra: Double, dec: Double, to date: Date) -> (ra: Double, dec: Double) {
        let years = (julianDay(date) - 2451545) / 365.25
        let r = rad(ra), d = rad(min(max(dec, -89.9), 89.9))
        let dRA = (3.075 + 1.336 * sin(r) * tan(d)) * years * 15 / 3600
        let dDec = 20.04 * cos(r) * years / 3600
        return (rev(ra + dRA), dec + dDec)
    }
}

// MARK: - Satellites

/// Two-line element set, as published by CelesTrak.
struct TLE: Codable, Hashable {
    var name: String
    var line1: String
    var line2: String
}

/// Satellite positions from TLE mean elements with the main effect of Earth's flattening
/// (J2) and the drag term. Simpler than full SGP4: about 10 km off over a day for the
/// ISS, about a degree on the sky, which is plenty for a map.
struct SatelliteOrbit {
    let name: String
    private let epoch: Date
    private let inclination, raan, eccentricity, argumentOfPerigee, meanAnomaly: Double
    private let meanMotion, semiMajorAxis, ndot2: Double  // rad/min, Earth radii, rad/min²
    private let raanRate, perigeeRate, anomalyRate: Double  // rad/min

    private static let xke = 0.0743669161, ck2 = 5.413080e-4, earthRadiusKm = 6378.135

    init?(_ tle: TLE) {
        func field(_ line: String, _ from: Int, _ to: Int) -> String? {
            let chars = Array(line)
            guard chars.count >= to else { return nil }
            return String(chars[from..<to]).trimmingCharacters(in: .whitespaces)
        }
        guard let yy = field(tle.line1, 18, 20).flatMap(Int.init),
              let dayOfYear = field(tle.line1, 20, 32).flatMap(Double.init),
              let ndot2Text = field(tle.line1, 33, 43),
              let inc = field(tle.line2, 8, 16).flatMap(Double.init),
              let node = field(tle.line2, 17, 25).flatMap(Double.init),
              let eccText = field(tle.line2, 26, 33),
              let ecc = Double("0." + eccText),
              let argp = field(tle.line2, 34, 42).flatMap(Double.init),
              let anomaly = field(tle.line2, 43, 51).flatMap(Double.init),
              let revsPerDay = field(tle.line2, 52, 63).flatMap(Double.init),
              revsPerDay > 0
        else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let year = yy < 57 ? 2000 + yy : 1900 + yy
        guard let january1 = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) else { return nil }

        // TLEs write numbers like "-.00002182" and " .00001234".
        let ndot2Normalized: String
        if ndot2Text.hasPrefix("-.") {
            ndot2Normalized = "-0" + ndot2Text.dropFirst()
        } else if ndot2Text.hasPrefix("+.") {
            ndot2Normalized = "0" + ndot2Text.dropFirst()
        } else if ndot2Text.hasPrefix(".") {
            ndot2Normalized = "0" + ndot2Text
        } else {
            ndot2Normalized = ndot2Text
        }
        let ndot2Value = Double(ndot2Normalized) ?? 0

        name = tle.name
        epoch = january1.addingTimeInterval((dayOfYear - 1) * 86400)
        inclination = Astronomy.rad(inc)
        raan = Astronomy.rad(node)
        eccentricity = ecc
        argumentOfPerigee = Astronomy.rad(argp)
        meanAnomaly = Astronomy.rad(anomaly)
        ndot2 = ndot2Value * 2 * .pi / (1440 * 1440)

        // Recover the semi-major axis the way SGP4 does.
        let n0 = revsPerDay * 2 * .pi / 1440
        let cosi = cos(inclination), theta2 = cosi * cosi
        let beta0 = (1 - ecc * ecc).squareRoot()
        let a1 = pow(Self.xke / n0, 2.0 / 3.0)
        let del1 = 1.5 * Self.ck2 * (3 * theta2 - 1) / (a1 * a1 * beta0 * beta0 * beta0)
        let a0 = a1 * (1 - del1 / 3 - del1 * del1 - 134.0 / 81.0 * del1 * del1 * del1)
        let del0 = 1.5 * Self.ck2 * (3 * theta2 - 1) / (a0 * a0 * beta0 * beta0 * beta0)
        meanMotion = n0 / (1 + del0)
        semiMajorAxis = a0 / (1 - del0)

        let p = semiMajorAxis * (1 - ecc * ecc)
        let factor = 3 * Self.ck2 * meanMotion / (p * p)
        let sini2 = 1 - theta2
        raanRate = -factor * cosi
        perigeeRate = factor * (2 - 2.5 * sini2)
        anomalyRate = meanMotion + factor * beta0 * (1 - 1.5 * sini2)
    }

    /// Position in km, Earth-centered, equator and equinox of date.
    func position(at date: Date) -> SIMD3<Double> {
        let t = date.timeIntervalSince(epoch) / 60
        let node = raan + raanRate * t
        let argp = argumentOfPerigee + perigeeRate * t
        var M = (meanAnomaly + anomalyRate * t + ndot2 * t * t).truncatingRemainder(dividingBy: 2 * .pi)
        if M < 0 { M += 2 * .pi }
        let e = eccentricity
        let E = Astronomy.kepler(M, e)
        let xv = semiMajorAxis * (cos(E) - e)
        let yv = semiMajorAxis * (1 - e * e).squareRoot() * sin(E)
        let v = atan2(yv, xv), r = hypot(xv, yv) * Self.earthRadiusKm
        let u = v + argp, i = inclination
        return SIMD3(
            r * (cos(node) * cos(u) - sin(node) * sin(u) * cos(i)),
            r * (sin(node) * cos(u) + cos(node) * sin(u) * cos(i)),
            r * sin(u) * sin(i)
        )
    }

    func horizontal(observer: Observer, date: Date) -> Horizontal {
        let p = position(at: date)
        let theta = Astronomy.rad(Astronomy.gmst(date))
        let x = p.x * cos(theta) + p.y * sin(theta)
        let y = -p.x * sin(theta) + p.y * cos(theta)
        let z = p.z

        let a = 6378.137, f = 1 / 298.257223563
        let e2 = f * (2 - f)
        let lat = Astronomy.rad(observer.latitude), lon = Astronomy.rad(observer.longitude)
        let N = a / (1 - e2 * sin(lat) * sin(lat)).squareRoot()
        let rx = x - N * cos(lat) * cos(lon)
        let ry = y - N * cos(lat) * sin(lon)
        let rz = z - N * (1 - e2) * sin(lat)

        let east = -sin(lon) * rx + cos(lon) * ry
        let north = -sin(lat) * cos(lon) * rx - sin(lat) * sin(lon) * ry + cos(lat) * rz
        let up = cos(lat) * cos(lon) * rx + cos(lat) * sin(lon) * ry + sin(lat) * rz
        return Horizontal(
            altitude: Astronomy.deg(atan2(up, hypot(east, north))),
            azimuth: Astronomy.rev(Astronomy.deg(atan2(east, north)))
        )
    }
}
