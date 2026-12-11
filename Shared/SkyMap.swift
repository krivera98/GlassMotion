import SwiftUI
import WidgetKit

/// Everything on the sky map for one moment and place, as directions in the sky.
struct SkyScene {
    enum Kind {
        case sun, moon, planet, satellite, telescope, starTrail
    }

    struct Track {
        var kind: Kind
        var points: [Horizontal]
    }

    struct Marker {
        var name: String
        var kind: Kind
        var position: Horizontal
    }

    struct StarPoint {
        var position: Horizontal
        var magnitude: Double
        var colorIndex: Double
    }

    var date: Date
    var observer: Observer
    var stars: [StarPoint] = []
    var tracks: [Track] = []
    var markers: [Marker] = []

    /// Builds the scene.
    /// - Planets, the Sun, the Moon and JWST: their path over the next 24 hours.
    /// - Satellites: their path from 10 minutes ago to 100 minutes ahead, about one orbit.
    /// - The brightest stars: their full daily circle, faintly.
    static func make(date: Date, observer: Observer, satellites: [TLE]) -> SkyScene {
        var scene = SkyScene(date: date, observer: observer)
        let sidereal = Astronomy.gmst(date)

        for star in BrightStars.all {
            let eq = Astronomy.precessed(ra: star.ra, dec: star.dec, to: date)
            let position = Astronomy.horizontal(ra: eq.ra, dec: eq.dec, observer: observer, siderealTime: sidereal)
            scene.stars.append(StarPoint(position: position, magnitude: star.magnitude, colorIndex: star.colorIndex))

            if star.magnitude < 1.3 {
                let trail = stride(from: 0.0, through: 360.0, by: 3.0).map {
                    Astronomy.horizontal(ra: eq.ra, dec: eq.dec, observer: observer, siderealTime: sidereal + $0)
                }
                scene.tracks.append(Track(kind: .starTrail, points: trail))
            }
        }

        let day = stride(from: 0.0, through: 24 * 3600, by: 600).map { date.addingTimeInterval($0) }
        for body in Astronomy.Body.allCases {
            let kind: Kind = body == .sun ? .sun : body == .moon ? .moon : .planet
            let path = day.map { Astronomy.horizontal(body, observer: observer, date: $0) }
            scene.tracks.append(Track(kind: kind, points: path))
            scene.markers.append(Marker(name: body.displayName, kind: kind, position: path[0]))
        }

        // JWST orbits the Sun-Earth L2 point, 1.5 million km away on the night side: close
        // to the point opposite the Sun (within about 15 degrees), so it is drawn there.
        let jwstPath = day.map { moment -> Horizontal in
            let sun = Astronomy.equatorial(.sun, at: moment)
            return Astronomy.horizontal(ra: Astronomy.rev(sun.ra + 180), dec: -sun.dec,
                                        observer: observer, siderealTime: Astronomy.gmst(moment))
        }
        scene.tracks.append(Track(kind: .telescope, points: jwstPath))
        scene.markers.append(Marker(name: "JWST", kind: .telescope, position: jwstPath[0]))

        let orbit = stride(from: -600.0, through: 6000, by: 30).map { date.addingTimeInterval($0) }
        for tle in satellites {
            guard let satellite = SatelliteOrbit(tle) else { continue }
            let path = orbit.map { satellite.horizontal(observer: observer, date: $0) }
            scene.tracks.append(Track(kind: .satellite, points: path))
            scene.markers.append(Marker(name: tle.name, kind: .satellite,
                                        position: satellite.horizontal(observer: observer, date: date)))
        }
        return scene
    }

    /// Markers above the horizon, highest first.
    var visibleMarkers: [Marker] {
        markers.filter { $0.position.altitude > 0 }.sorted { $0.position.altitude > $1.position.altitude }
    }
}

/// Draws a SkyScene: the sky overhead with the zenith in the middle, north up and east to
/// the left (as when lying on your back with your head to the north), the horizon a faint
/// circle. Below-horizon parts continue past it, dimmed, so paths run off the edges.
enum SkyPainter {
    static let gold = Color(red: 1.0, green: 0.86, blue: 0.62)
    static let sunColor = Color(red: 1.0, green: 0.74, blue: 0.36)
    static let moonColor = Color(red: 0.88, green: 0.90, blue: 0.96)
    static let satelliteColor = Color(red: 0.72, green: 0.88, blue: 1.0)
    static let telescopeColor = Color(red: 1.0, green: 0.70, blue: 0.82)

    private static func color(for kind: SkyScene.Kind) -> Color {
        switch kind {
        case .sun: return sunColor
        case .moon: return moonColor
        case .planet: return gold
        case .satellite: return satelliteColor
        case .telescope: return telescopeColor
        case .starTrail: return .white
        }
    }

    struct Projection {
        var center: CGPoint
        var radius: CGFloat  // the horizon

        /// Stereographic projection; nil far below the horizon.
        func point(_ h: Horizontal) -> CGPoint? {
            let zenithDistance = Astronomy.rad(90 - h.altitude)
            guard zenithDistance < Astronomy.rad(140) else { return nil }
            let rho = radius * CGFloat(tan(zenithDistance / 2))
            let az = Astronomy.rad(h.azimuth)
            return CGPoint(x: center.x - rho * CGFloat(sin(az)), y: center.y - rho * CGFloat(cos(az)))
        }
    }

    /// With `transparent`, no black sky or background specks: just the stars, paths and
    /// bodies, for the Glass style.
    static func draw(_ scene: SkyScene, in context: inout GraphicsContext, size: CGSize,
                     showLabels: Bool, transparent: Bool = false) {
        let unit = min(size.width, size.height) / 360  // 1 at a 360-point-wide map
        let projection = Projection(
            center: CGPoint(x: size.width / 2, y: size.height / 2),
            radius: max(size.width, size.height) * 0.46
        )

        if !transparent {
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            drawDust(in: &context, size: size, unit: unit)
        }

        // Horizon
        let horizon = Path(ellipseIn: CGRect(
            x: projection.center.x - projection.radius, y: projection.center.y - projection.radius,
            width: projection.radius * 2, height: projection.radius * 2))
        context.stroke(horizon, with: .color(.white.opacity(0.10)), lineWidth: 0.6 * unit)

        // Paths: star trails first (faintest), satellites last (on top).
        let order: [SkyScene.Kind] = [.starTrail, .telescope, .planet, .moon, .sun, .satellite]
        for kind in order {
            for track in scene.tracks where track.kind == kind {
                drawTrack(track, projection: projection, in: &context, unit: unit)
            }
        }

        // Stars
        for star in scene.stars {
            guard let p = projection.point(star.position) else { continue }
            let r = max(0.35, (5.0 - star.magnitude) * 0.42) * unit
            let below = star.position.altitude < 0
            let opacity = (below ? 0.25 : 1.0) * min(1, 0.35 + (4.5 - star.magnitude) * 0.2)
            context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                         with: .color(starColor(star.colorIndex).opacity(opacity)))
        }

        // Bodies. Above-horizon ones first, so their labels win when space runs out.
        var labelRects: [CGRect] = []
        let markers = scene.markers.sorted { ($0.position.altitude >= 0 ? 0 : 1) < ($1.position.altitude >= 0 ? 0 : 1) }
        for marker in markers {
            guard let p = projection.point(marker.position) else { continue }
            let below = marker.position.altitude < 0
            let base: CGFloat
            switch marker.kind {
            case .sun: base = 5.5
            case .moon: base = 5
            case .satellite, .telescope: base = 2.6
            default: base = 3.4
            }
            let r = base * unit
            let tint = color(for: marker.kind)
            let glow = r * 4
            context.fill(
                Path(ellipseIn: CGRect(x: p.x - glow, y: p.y - glow, width: glow * 2, height: glow * 2)),
                with: .radialGradient(Gradient(colors: [tint.opacity(below ? 0.15 : 0.45), .clear]),
                                      center: p, startRadius: 0, endRadius: glow))
            context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                         with: .color(tint.opacity(below ? 0.35 : 1)))

            if showLabels {
                let label = context.resolve(Text(marker.name)
                    .font(.system(size: 8.5 * unit, weight: .medium, design: .rounded))
                    .foregroundColor(tint.opacity(below ? 0.35 : 0.85)))
                let labelSize = label.measure(in: size)
                // Try beside the body, then below, then above-left; skip if all overlap.
                let spots = [
                    CGPoint(x: p.x + r + 3 * unit, y: p.y - r - 1 * unit - labelSize.height),
                    CGPoint(x: p.x + r + 3 * unit, y: p.y + r + 1 * unit),
                    CGPoint(x: p.x - r - 3 * unit - labelSize.width, y: p.y - r - 1 * unit - labelSize.height),
                    CGPoint(x: p.x - r - 3 * unit - labelSize.width, y: p.y + r + 1 * unit),
                ]
                if let spot = spots.map({ CGRect(origin: $0, size: labelSize) })
                    .first(where: { rect in !labelRects.contains { $0.intersects(rect) } }) {
                    labelRects.append(spot)
                    context.draw(label, in: spot)
                }
            }
        }

        if showLabels {
            drawCompass(projection: projection, in: &context, size: size, unit: unit)
        }
    }

    private static func drawTrack(_ track: SkyScene.Track, projection: Projection,
                                  in context: inout GraphicsContext, unit: CGFloat) {
        // Continuous subpaths, so the dot spacing runs evenly along each path.
        var above = Path(), below = Path()
        var aboveOpen = false, belowOpen = false
        var previous: (point: CGPoint, isAbove: Bool)?
        for h in track.points {
            guard let p = projection.point(h) else {
                previous = nil; aboveOpen = false; belowOpen = false
                continue
            }
            let isAbove = h.altitude >= 0
            if let prev = previous, hypot(p.x - prev.point.x, p.y - prev.point.y) < projection.radius {
                if isAbove && prev.isAbove {
                    if !aboveOpen { above.move(to: prev.point); aboveOpen = true }
                    above.addLine(to: p)
                    belowOpen = false
                } else {
                    if !belowOpen { below.move(to: prev.point); belowOpen = true }
                    below.addLine(to: p)
                    aboveOpen = false
                }
            } else {
                aboveOpen = false; belowOpen = false
            }
            previous = (p, isAbove)
        }
        let tint = color(for: track.kind)
        let isTrail = track.kind == .starTrail
        let isSatellite = track.kind == .satellite
        let width = (isTrail ? 0.7 : isSatellite ? 1.05 : 0.9) * unit
        let gap = (isTrail ? 3.2 : 2.8) * unit
        let dots = StrokeStyle(lineWidth: width, lineCap: .round, dash: [0.01, gap])
        context.stroke(above, with: .color(tint.opacity(isTrail ? 0.16 : isSatellite ? 0.85 : 0.7)), style: dots)
        context.stroke(below, with: .color(tint.opacity(isTrail ? 0.06 : 0.2)), style: dots)
    }

    /// Faint fixed specks so the background reads as deep space.
    private static func drawDust(in context: inout GraphicsContext, size: CGSize, unit: CGFloat) {
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(seed >> 33) / CGFloat(1 << 31)
        }
        let count = Int(size.width * size.height / 700)
        for _ in 0..<count {
            let x = next() * size.width, y = next() * size.height
            let r = (0.25 + next() * 0.45) * unit
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .color(.white.opacity(Double(0.08 + next() * 0.3))))
        }
    }

    private static func drawCompass(projection: Projection, in context: inout GraphicsContext,
                                    size: CGSize, unit: CGFloat) {
        let inset = 10 * unit
        let marks: [(String, CGPoint)] = [
            ("N", CGPoint(x: projection.center.x, y: max(inset, projection.center.y - projection.radius + inset))),
            ("S", CGPoint(x: projection.center.x, y: min(size.height - inset, projection.center.y + projection.radius - inset))),
            ("E", CGPoint(x: max(inset, projection.center.x - projection.radius + inset), y: projection.center.y)),
            ("W", CGPoint(x: min(size.width - inset, projection.center.x + projection.radius - inset), y: projection.center.y)),
        ]
        for (letter, point) in marks {
            context.draw(Text(letter)
                .font(.system(size: 8 * unit, weight: .semibold, design: .rounded))
                .foregroundColor(.white.opacity(0.35)), at: point)
        }
    }

    private static func starColor(_ colorIndex: Double) -> Color {
        switch colorIndex {
        case ..<0.0: return Color(red: 0.75, green: 0.85, blue: 1.0)
        case ..<0.5: return Color(red: 0.95, green: 0.97, blue: 1.0)
        case ..<1.0: return Color(red: 1.0, green: 0.95, blue: 0.85)
        default: return Color(red: 1.0, green: 0.82, blue: 0.65)
        }
    }
}

/// The sky map as an image. In color it keeps its colors on a Clear or Tinted (Liquid
/// Glass) Home Screen, like the GIF widget. As glass it has no background, and iOS draws
/// the stars and paths in the Home Screen's glass tint over the wallpaper.
struct SkyMapImage: View {
    let scene: SkyScene
    var showLabels = true
    var glass = false

    var body: some View {
        GeometryReader { geometry in
            Image(size: geometry.size, opaque: !glass) { context in
                SkyPainter.draw(scene, in: &context, size: geometry.size,
                                showLabels: showLabels, transparent: glass)
            }
            .widgetAccentedRenderingMode(glass ? .accented : .fullColor)
        }
    }
}

extension Horizontal {
    /// "42° up, SE"
    var description: String {
        let points = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let compass = points[Int((azimuth + 22.5) / 45) % 8]
        return "\(Int(altitude.rounded()))° up, \(compass)"
    }
}
