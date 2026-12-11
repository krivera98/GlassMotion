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
    var moon: MoonInfo?

    struct MoonInfo {
        /// Lit fraction, 0 (new) to 1 (full).
        var illumination: Double
        var waxing: Bool
        var isUp: Bool
        var nextRise: Date?
        var nextSet: Date?

        var phaseName: String {
            switch illumination {
            case ..<0.03: return "New Moon"
            case 0.97...: return "Full Moon"
            case 0.47..<0.53: return waxing ? "First Quarter" : "Last Quarter"
            case ..<0.47: return waxing ? "Waxing Crescent" : "Waning Crescent"
            default: return waxing ? "Waxing Gibbous" : "Waning Gibbous"
            }
        }
    }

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

        scene.moon = moonInfo(date: date, observer: observer,
                              path: scene.tracks.first { $0.kind == .moon }?.points ?? [])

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

    /// Phase from the Moon-Sun angle; rise and set from its 24-hour path (10-minute steps).
    private static func moonInfo(date: Date, observer: Observer, path: [Horizontal]) -> MoonInfo {
        let moon = Astronomy.equatorial(.moon, at: date), sun = Astronomy.equatorial(.sun, at: date)
        let d1 = Astronomy.rad(moon.dec), d2 = Astronomy.rad(sun.dec)
        let cosElongation = sin(d1) * sin(d2) + cos(d1) * cos(d2) * cos(Astronomy.rad(moon.ra - sun.ra))
        var info = MoonInfo(illumination: (1 - cosElongation) / 2,
                            waxing: Astronomy.rev(moon.ra - sun.ra) < 180,
                            isUp: (path.first?.altitude ?? -1) > 0)
        for i in path.indices.dropFirst() {
            let a0 = path[i - 1].altitude, a1 = path[i].altitude
            guard (a0 < 0) != (a1 < 0) else { continue }
            let when = date.addingTimeInterval((Double(i - 1) + a0 / (a0 - a1)) * 600)
            if a1 >= 0, info.nextRise == nil { info.nextRise = when }
            if a1 < 0, info.nextSet == nil { info.nextSet = when }
        }
        return info
    }

    /// Markers above the horizon, highest first.
    var visibleMarkers: [Marker] {
        markers.filter { $0.position.altitude > 0 }.sorted { $0.position.altitude > $1.position.altitude }
    }
}

/// Draws a SkyScene as a dome: the sky's half-sphere seen from a little above, with the
/// horizon as a flattened circle at the base. It faces south (north in the southern
/// hemisphere), so the Sun, Moon and planets rise on the left, arc over the dome and set on
/// the right. The half of the sky behind you is drawn dimmer.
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

    /// The sky as seen from inside it: standing in the middle, facing south (north in the
    /// southern hemisphere) and looking up at `lookUp`, through a wide fisheye
    /// (stereographic) lens. The horizon curves up at the sides and the lines of the dome
    /// meet overhead.
    struct Projection {
        var center: CGPoint
        var scale: CGFloat
        var facingSouth: Bool
        var lookUp: Double

        /// Lens coordinates: x to the right, y up, and z along the view (negative behind).
        func lens(_ h: Horizontal) -> (x: Double, y: Double, z: Double) {
            let alt = Astronomy.rad(h.altitude), az = Astronomy.rad(h.azimuth)
            var east = sin(az) * cos(alt), north = cos(az) * cos(alt)
            let up = sin(alt)
            if !facingSouth { east = -east; north = -north }
            let z = -north * cos(lookUp) + up * sin(lookUp)
            let y = north * sin(lookUp) + up * cos(lookUp)
            let k = 2 / max(0.05, 1 + z)
            return (-east * k, y * k, z)
        }

        /// Screen point, and whether it's behind and above you (drawn dimmer).
        func project(_ h: Horizontal) -> (point: CGPoint, behind: Bool) {
            let l = lens(h)
            return (CGPoint(x: center.x + scale * CGFloat(l.x), y: center.y - scale * CGFloat(l.y)), l.z < -0.1)
        }

        /// Nil below the horizon or too far behind to show.
        func point(_ h: Horizontal) -> CGPoint? {
            guard h.altitude >= -0.5, lens(h).z > -0.35 else { return nil }
            return project(h).point
        }

        /// Screen angle from `point` toward a sky direction, even one below the horizon.
        func angle(from point: CGPoint, toward h: Horizontal) -> CGFloat {
            let target = project(h).point
            return atan2(target.y - point.y, target.x - point.x)
        }

        /// A line through the sky, broken where it leaves the view.
        func line(through points: [Horizontal]) -> Path {
            var path = Path()
            var open = false
            for h in points {
                if let p = point(h) {
                    if open { path.addLine(to: p) } else { path.move(to: p); open = true }
                } else {
                    open = false
                }
            }
            return path
        }

        /// A circle of equal altitude (the horizon at 0).
        func ring(altitude: Double) -> Path {
            line(through: stride(from: 0.0, through: 360, by: 2).map { Horizontal(altitude: altitude, azimuth: $0) })
        }

        /// A rib of the dome: from the horizon at `azimuth` up to the zenith.
        func rib(azimuth: Double) -> Path {
            line(through: stride(from: 0.0, through: 90, by: 1.5).map { Horizontal(altitude: $0, azimuth: azimuth) })
        }

        /// The azimuth straight ahead.
        var facing: Double { facingSouth ? 180 : 0 }
    }

    /// With `transparent`, no black sky or background specks: just the dome, stars, paths
    /// and bodies, for the Glass style.
    static func draw(_ scene: SkyScene, in context: inout GraphicsContext, size: CGSize,
                     showLabels: Bool, transparent: Bool = false) {
        // 1 at a 360-point map; wide maps go by their width too, so labels stay readable.
        let unit = max(min(size.width, size.height) / 360, max(size.width, size.height) / 600)
        let margin = 6 * unit
        let wide = size.width > size.height * 1.6
        let lookUp = Astronomy.rad(wide ? 28 : 42)
        // Where the horizon ahead and the zenith land on the lens, to fit both.
        let horizonY = CGFloat(-2 * tan(lookUp / 2))
        let zenithY = CGFloat(2 * cos(lookUp) / (1 + sin(lookUp)))
        let scale = min((size.height - 2 * margin - 8 * unit) / (zenithY - horizonY),
                        size.width / (wide ? 4.1 : 2.5))
        let projection = Projection(
            center: CGPoint(x: size.width / 2, y: size.height - margin - 6 * unit + scale * horizonY),
            scale: scale, facingSouth: scene.observer.latitude >= 0, lookUp: lookUp)

        if !transparent {
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            drawDust(in: &context, size: size, unit: unit)
        }

        // The dome around you: ribs meeting overhead, height rings, a glow along the
        // horizon and the ground below it.
        for azimuth in stride(from: 0.0, to: 360, by: 30) {
            context.stroke(projection.rib(azimuth: azimuth), with: .color(.white.opacity(0.07)), lineWidth: 0.5 * unit)
        }
        for altitude in [30.0, 60.0] {
            context.stroke(projection.ring(altitude: altitude), with: .color(.white.opacity(0.09)),
                           style: StrokeStyle(lineWidth: 0.5 * unit, dash: [1.5 * unit, 2.5 * unit]))
        }
        let horizon = projection.line(through: stride(from: projection.facing - 150, through: projection.facing + 150, by: 2)
            .map { Horizontal(altitude: 0, azimuth: ($0 + 360).truncatingRemainder(dividingBy: 360)) })
        var ground = horizon
        ground.addLine(to: CGPoint(x: size.width + 50, y: size.height + 50))
        ground.addLine(to: CGPoint(x: -50, y: size.height + 50))
        ground.closeSubpath()
        var glow = context
        glow.addFilter(.blur(radius: 14 * unit))
        var glowShape = horizon
        glowShape.addLine(to: CGPoint(x: size.width + 50, y: projection.center.y + 60 * unit))
        glowShape.addLine(to: CGPoint(x: -50, y: projection.center.y + 60 * unit))
        glowShape.closeSubpath()
        glow.fill(glowShape, with: .color(Color(red: 0.3, green: 0.38, blue: 0.6).opacity(transparent ? 0.18 : 0.28)))
        context.fill(ground, with: .color(transparent ? Color.black.opacity(0.3) : Color(red: 0.055, green: 0.063, blue: 0.086)))
        context.stroke(horizon, with: .color(.white.opacity(0.28)), lineWidth: 0.7 * unit)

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
            let behind = projection.project(star.position).behind
            let opacity = (behind ? 0.45 : 1.0) * min(1, 0.35 + (4.5 - star.magnitude) * 0.2)
            context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                         with: .color(starColor(star.colorIndex).opacity(opacity)))
        }

        // Bodies. Ones in front first, so their labels win when space runs out.
        var labelRects: [CGRect] = []
        let markers = scene.markers.sorted {
            (projection.project($0.position).behind ? 1 : 0) < (projection.project($1.position).behind ? 1 : 0)
        }
        for marker in markers {
            guard let p = projection.point(marker.position) else { continue }
            // Drawn dimmer when on the half of the sky behind the viewer.
            let below = projection.project(marker.position).behind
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
            if marker.kind == .moon, let moon = scene.moon,
               let sun = scene.markers.first(where: { $0.kind == .sun }) {
                // Phase, with the lit side toward the Sun.
                context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                             with: .color(tint.opacity(below ? 0.08 : 0.2)))
                context.fill(moonPhasePath(center: p, radius: r, illumination: moon.illumination,
                                           litAngle: projection.angle(from: p, toward: sun.position)),
                             with: .color(tint.opacity(below ? 0.35 : 1)))
            } else {
                context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                             with: .color(tint.opacity(below ? 0.35 : 1)))
            }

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
        if let moon = scene.moon {
            drawMoonBadge(moon, southern: scene.observer.latitude < 0, detailed: showLabels,
                          in: &context, size: size, unit: unit)
        }
    }

    /// The lit part of a disc: the limb on the side `litAngle` points to, closed by the
    /// terminator (a half ellipse).
    static func moonPhasePath(center: CGPoint, radius r: CGFloat, illumination: Double, litAngle: CGFloat) -> Path {
        var path = Path()
        let steps = 24
        for step in 0...steps {
            let a = -CGFloat.pi / 2 + CGFloat.pi * CGFloat(step) / CGFloat(steps)
            let point = CGPoint(x: r * cos(a), y: r * sin(a))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        let terminator = r * CGFloat(1 - 2 * illumination)
        for step in 0...steps {
            let a = CGFloat.pi / 2 - CGFloat.pi * CGFloat(step) / CGFloat(steps)
            path.addLine(to: CGPoint(x: terminator * cos(a), y: r * sin(a)))
        }
        path.closeSubpath()
        return path.applying(CGAffineTransform(rotationAngle: litAngle)
            .concatenating(CGAffineTransform(translationX: center.x, y: center.y)))
    }

    /// Top-left corner: the Moon's phase, how much is lit, and when it next rises or
    /// sets, so it's there even when the Moon is below the horizon.
    private static func drawMoonBadge(_ moon: SkyScene.MoonInfo, southern: Bool, detailed: Bool,
                                      in context: inout GraphicsContext, size: CGSize, unit: CGFloat) {
        let r = 6.5 * unit
        let inset = 10 * unit
        let center = CGPoint(x: inset + r, y: inset + r)
        // As seen from the northern hemisphere a waxing Moon is lit on the right.
        let litOnRight = moon.waxing != southern
        context.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                     with: .color(moonColor.opacity(0.18)))
        context.fill(moonPhasePath(center: center, radius: r, illumination: moon.illumination,
                                   litAngle: litOnRight ? 0 : .pi),
                     with: .color(moonColor))

        let percent = "\(Int((moon.illumination * 100).rounded()))%"
        var lines = [detailed ? "\(moon.phaseName) · \(percent)" : percent]
        if detailed {
            if moon.isUp, let set = moon.nextSet {
                lines.append("Moon sets \(set.formatted(date: .omitted, time: .shortened))")
            } else if !moon.isUp, let rise = moon.nextRise {
                lines.append("Moon rises \(rise.formatted(date: .omitted, time: .shortened))")
            }
        }
        let text = context.resolve(Text(lines.joined(separator: "\n"))
            .font(.system(size: 7.5 * unit, weight: .medium, design: .rounded))
            .foregroundColor(moonColor.opacity(0.85)))
        context.draw(text, at: CGPoint(x: center.x + r + 4 * unit, y: center.y), anchor: .leading)
    }

    private static func drawTrack(_ track: SkyScene.Track, projection: Projection,
                                  in context: inout GraphicsContext, unit: CGFloat) {
        // Continuous subpaths, so the dot spacing runs evenly along each path. Parts behind
        // you go in a dimmer path; below the horizon or out of view, nothing.
        var front = Path(), behind = Path()
        var frontOpen = false, behindOpen = false
        var previous: (point: CGPoint, behind: Bool)?
        let jump = projection.scale * 1.5
        for h in track.points {
            guard projection.point(h) != nil else {
                previous = nil; frontOpen = false; behindOpen = false
                continue
            }
            let (p, isBehind) = projection.project(h)
            if let prev = previous, hypot(p.x - prev.point.x, p.y - prev.point.y) < jump {
                if isBehind && prev.behind {
                    if !behindOpen { behind.move(to: prev.point); behindOpen = true }
                    behind.addLine(to: p)
                    frontOpen = false
                } else {
                    if !frontOpen { front.move(to: prev.point); frontOpen = true }
                    front.addLine(to: p)
                    behindOpen = false
                }
            } else {
                frontOpen = false; behindOpen = false
            }
            previous = (p, isBehind)
        }
        let tint = color(for: track.kind)
        let isTrail = track.kind == .starTrail
        let isSatellite = track.kind == .satellite
        let width = (isTrail ? 0.7 : isSatellite ? 1.05 : 0.9) * unit
        let gap = (isTrail ? 3.2 : 2.8) * unit
        let dots = StrokeStyle(lineWidth: width, lineCap: .round, dash: [0.01, gap])
        let strength = isTrail ? 0.16 : isSatellite ? 0.85 : 0.7
        context.stroke(front, with: .color(tint.opacity(strength)), style: dots)
        context.stroke(behind, with: .color(tint.opacity(strength * 0.4)), style: dots)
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

    /// Compass points along the horizon ahead.
    private static func drawCompass(projection: Projection, in context: inout GraphicsContext,
                                    size: CGSize, unit: CGFloat) {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        for (index, name) in names.enumerated() {
            let azimuth = Double(index) * 45
            guard let p = projection.point(Horizontal(altitude: 0, azimuth: azimuth)),
                  p.x > 6 * unit, p.x < size.width - 6 * unit else { continue }
            context.draw(Text(name)
                .font(.system(size: 7.5 * unit, weight: .semibold, design: .rounded))
                .foregroundColor(.white.opacity(0.45)),
                         at: CGPoint(x: p.x, y: min(size.height - 5 * unit, p.y + 8 * unit)))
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
