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

    /// The sky painted on a dome ceiling right above you: you stand under its center and
    /// look straight up, so its base is a circle overhead with the oculus in the middle
    /// and the panels shrink toward it. North is at the top (south in the southern
    /// hemisphere) and east on the left, as the sky looks when you lie on your back.
    /// Square maps show the whole circle with its ledge; wide ones are zoomed in so the
    /// sky fills them edge to edge.
    struct Projection {
        /// The dome has radius 1 and its base sits `height` above your eyes; you stand
        /// `back` from its center (0: directly underneath).
        let height: Double
        let back: Double
        let facingSouth: Bool
        let forward: SIMD3<Double>
        let up: SIMD3<Double>
        /// Zoomed in to fill a wide map; the ledge is cut off.
        let zoomed: Bool
        var scale: CGFloat = 1
        var shift: CGPoint = .zero

        /// The ledge around the base reaches this far from the dome's center.
        static let ledge = 1.13

        init(size: CGSize, facingSouth: Bool, margin: CGFloat) {
            height = 0.8
            back = 0
            self.facingSouth = facingSouth
            // Looking straight up at the oculus.
            forward = SIMD3(0, 0, 1)
            up = SIMD3(0, 1, 0)
            zoomed = size.width > size.height * 1.6
            // Straight up, a point at distance r from the center of the base is r / height
            // from the middle of the view.
            if zoomed {
                // The opening reaches the corners.
                scale = (size.width * size.width + size.height * size.height).squareRoot() / 2 * CGFloat(height)
            } else {
                scale = (min(size.width, size.height) / 2 - margin) * CGFloat(height / Self.ledge)
            }
            shift = CGPoint(x: size.width / 2, y: size.height / 2)
        }

        /// A point on the dome (or, with `radius` above 1, on the ledge around its base),
        /// in a frame where you face -y and east is +x.
        func domePoint(altitude: Double, azimuth: Double, radius: Double = 1, lift: Double = 0) -> SIMD3<Double> {
            let alt = Astronomy.rad(altitude), az = Astronomy.rad(azimuth)
            var east = sin(az) * cos(alt), north = cos(az) * cos(alt)
            if !facingSouth { east = -east; north = -north }
            return SIMD3(radius * east, radius * north, height + lift + radius * sin(alt))
        }

        /// Perspective from your eyes; nil behind you.
        private func lens(_ p: SIMD3<Double>) -> CGPoint? {
            let v = p - SIMD3<Double>(0, back, 0)
            let z = (v * forward).sum()
            guard z > 0.05 else { return nil }
            return CGPoint(x: CGFloat(-v.x / z), y: CGFloat((v * up).sum() / z))
        }

        func screen(_ p: SIMD3<Double>) -> CGPoint? {
            lens(p).map { CGPoint(x: shift.x + scale * $0.x, y: shift.y - scale * $0.y) }
        }

        /// Whether you can see a point of the dome through its opening.
        private func seen(_ p: SIMD3<Double>) -> Bool {
            guard p.z > height + 1e-6 else { return true }
            let t = height / p.z
            let x = t * p.x, y = back + t * (p.y - back)
            return x * x + y * y <= 1.0005
        }

        func project(_ h: Horizontal) -> (point: CGPoint, behind: Bool) {
            (screen(domePoint(altitude: h.altitude, azimuth: h.azimuth)) ?? .zero, false)
        }

        /// Nil below the horizon or out of sight.
        func point(_ h: Horizontal) -> CGPoint? {
            guard h.altitude >= -0.5 else { return nil }
            let p = domePoint(altitude: h.altitude, azimuth: h.azimuth)
            return seen(p) ? screen(p) : nil
        }

        /// Screen angle from `point` toward a sky direction, even one out of sight.
        func angle(from point: CGPoint, toward h: Horizontal) -> CGFloat {
            guard let target = screen(domePoint(altitude: h.altitude, azimuth: h.azimuth)) else { return 0 }
            return atan2(target.y - point.y, target.x - point.x)
        }

        /// A line over the dome, broken where it goes out of sight.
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

        func ring(altitude: Double) -> Path {
            line(through: stride(from: 0.0, through: 360, by: 2).map { Horizontal(altitude: altitude, azimuth: $0) })
        }

        func rib(azimuth: Double, from: Double = 0, to: Double) -> Path {
            line(through: stride(from: from, through: to, by: 1).map { Horizontal(altitude: $0, azimuth: azimuth) })
        }

        /// A level circle around the base (the ledge), closed.
        func level(radius: Double, lift: Double = 0) -> Path {
            var path = Path()
            var started = false
            for azimuth in stride(from: 0.0, through: 360, by: 2) {
                guard let p = screen(domePoint(altitude: 0, azimuth: azimuth, radius: radius, lift: lift)) else { continue }
                if started { path.addLine(to: p) } else { path.move(to: p); started = true }
            }
            path.closeSubpath()
            return path
        }
    }

    /// With `transparent`, no black sky or background specks: just the dome, stars, paths
    /// and bodies, for the Glass style.
    static func draw(_ scene: SkyScene, in context: inout GraphicsContext, size: CGSize,
                     showLabels: Bool, transparent: Bool = false) {
        // 1 at a 360-point map; wide maps go by their width too, so labels stay readable.
        let unit = max(min(size.width, size.height) / 360, max(size.width, size.height) / 600)
        let margin = 4 * unit
        let projection = Projection(size: size, facingSouth: scene.observer.latitude >= 0, margin: margin)
        drawCeiling(projection, in: &context, size: size, unit: unit, transparent: transparent)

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
                    .font(theme.font.font(8.5 * unit) ?? .system(size: 8.5 * unit, weight: .medium, design: .rounded))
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
            .font(theme.font.font(7.5 * unit) ?? .system(size: 7.5 * unit, weight: .medium, design: .rounded))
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
        let jump = projection.scale * 0.35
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

    /// The colors and font chosen for the widget; set by SkyMapImage before drawing.
    /// Per drawing (a task local), so two maps drawn at once, like the Home Screen and Lock
    /// Screen ones, can't swap colors or trip over each other.
    @TaskLocal static var theme: (color: ThemeColor, font: ThemeFont) = (.original, .original)

    /// The dome's metal, at a brightness (1 = as chosen).
    static func metal(_ k: Double, _ opacity: Double = 1) -> Color {
        let m = theme.color.metal
        return Color(red: min(1, m.0 * k), green: min(1, m.1 * k), blue: min(1, m.2 * k)).opacity(opacity)
    }

    static var bronze: Color { metal(1) }

    /// The ceiling around the dome, the night sky in its opening, the metal lattice of the
    /// glass panels, the oculus and the lit ledge at its base. The lattice is solid and
    /// warm, unlike the dotted paths of the sky.
    private static func drawCeiling(_ projection: Projection, in context: inout GraphicsContext,
                                    size: CGSize, unit: CGFloat, transparent: Bool) {
        let opening = projection.level(radius: 1)
        let ledge = projection.level(radius: Projection.ledge)
        if !transparent {
            // The night sky in the opening, with a glow toward its middle.
            context.fill(opening, with: .color(Color(red: 0.016, green: 0.024, blue: 0.05)))
            let box = opening.boundingRect
            context.fill(opening, with: .radialGradient(
                Gradient(colors: [Color(red: 0.16, green: 0.24, blue: 0.43).opacity(0.45), .clear]),
                center: CGPoint(x: box.midX, y: box.midY), startRadius: 0, endRadius: max(box.width, box.height) * 0.6))
        }

        // Lattice: a shadow line under each bar, then the lit metal.
        let bar = max(0.6, 0.75 * unit)
        var lattice = Path(), major = Path()
        for azimuth in stride(from: 0.0, to: 360, by: 10) {
            let isMajor = azimuth.truncatingRemainder(dividingBy: 30) == 0
            let path = projection.rib(azimuth: azimuth, to: isMajor || azimuth.truncatingRemainder(dividingBy: 20) == 0 ? 78 : 63)
            if isMajor { major.addPath(path) } else { lattice.addPath(path) }
        }
        for altitude in stride(from: 7.0, through: 77, by: 7) {
            let path = projection.ring(altitude: altitude)
            if altitude == 28 || altitude == 56 { major.addPath(path) } else { lattice.addPath(path) }
        }
        let strength = transparent ? 0.75 : 1.0
        let shadow = CGAffineTransform(translationX: 0, y: bar)
        context.stroke(lattice.applying(shadow), with: .color(.black.opacity(0.5 * strength)), lineWidth: bar)
        context.stroke(major.applying(shadow), with: .color(.black.opacity(0.5 * strength)), lineWidth: bar * 2)
        context.stroke(lattice, with: .color(bronze.opacity(0.42 * strength)), lineWidth: bar)
        context.stroke(major, with: .color(bronze.opacity(0.6 * strength)), lineWidth: bar * 2)

        // Oculus: rings and spokes at the top.
        context.stroke(projection.ring(altitude: 78), with: .color(bronze.opacity(0.7 * strength)), lineWidth: bar * 3)
        for altitude in [81.0, 84.0] {
            context.stroke(projection.ring(altitude: altitude), with: .color(bronze.opacity(0.55 * strength)), lineWidth: bar)
        }
        var spokes = Path()
        for azimuth in stride(from: 0.0, to: 360, by: 15) {
            spokes.addPath(projection.rib(azimuth: azimuth, from: 78, to: 90))
        }
        context.stroke(spokes, with: .color(bronze.opacity(0.45 * strength)), lineWidth: bar)

        // The ledge around the base: a carved band with small lights.
        var band = ledge
        band.addPath(opening)
        let bandBox = ledge.boundingRect
        context.fill(band, with: .linearGradient(
            Gradient(colors: [metal(0.58, transparent ? 0.45 : 1), metal(0.35, transparent ? 0.45 : 1)]),
            startPoint: CGPoint(x: 0, y: bandBox.minY), endPoint: CGPoint(x: 0, y: bandBox.maxY)),
                     style: FillStyle(eoFill: true))
        context.stroke(projection.level(radius: 1, lift: -0.07), with: .color(metal(0.76)), lineWidth: bar * 3.5)
        context.stroke(opening, with: .color(metal(1.3, 0.8)), lineWidth: bar * 1.5)
        context.stroke(ledge, with: .color(metal(0.43)), lineWidth: bar * 2)
        var lights: [CGPoint] = []
        for azimuth in stride(from: 6.0, to: 360, by: 12) where Int(azimuth) % 90 > 12 && Int(azimuth) % 90 < 78 {
            if let p = projection.screen(projection.domePoint(altitude: 0, azimuth: azimuth, radius: 1.07, lift: -0.02)) {
                lights.append(p)
            }
        }
        var bulbs = context
        bulbs.addFilter(.blur(radius: 3 * unit))
        for p in lights {
            bulbs.fill(Path(ellipseIn: CGRect(x: p.x - 4 * unit, y: p.y - 4 * unit, width: 8 * unit, height: 8 * unit)),
                       with: .color(Color(red: 1, green: 0.67, blue: 0.31).opacity(0.55)))
        }
        for p in lights {
            context.fill(Path(ellipseIn: CGRect(x: p.x - 1.1 * unit, y: p.y - 1.1 * unit, width: 2.2 * unit, height: 2.2 * unit)),
                         with: .color(Color(red: 1, green: 0.86, blue: 0.67)))
        }
    }

    /// N, E, S and W carved into the ledge; on a zoomed map, along its edges.
    private static func drawCompass(projection: Projection, in context: inout GraphicsContext,
                                    size: CGSize, unit: CGFloat) {
        let names = ["N", "E", "S", "W"]
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        for (index, name) in names.enumerated() {
            let azimuth = Double(index) * 90
            guard var p = projection.screen(projection.domePoint(altitude: 0, azimuth: azimuth,
                                                                   radius: (1 + Projection.ledge) / 2, lift: -0.02)) else { continue }
            if projection.zoomed {
                // Where the direction meets the edge of the map, a little inside.
                let dx = p.x - center.x, dy = p.y - center.y
                let inset = 9 * unit
                let t = min(abs(dx) > 0.01 ? (size.width / 2 - inset) / abs(dx) : .infinity,
                            abs(dy) > 0.01 ? (size.height / 2 - inset) / abs(dy) : .infinity)
                p = CGPoint(x: center.x + dx * t, y: center.y + dy * t)
            }
            context.draw(Text(name)
                .font(theme.font.font(9 * unit, bold: true) ?? .system(size: 9 * unit, weight: .bold, design: .serif))
                .foregroundColor(metal(1.6).opacity(projection.zoomed ? 0.75 : 0.9)), at: p)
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
    var color: ThemeColor = .original
    var font: ThemeFont = .original

    var body: some View {
        GeometryReader { geometry in
            Image(size: geometry.size) { context in
                SkyPainter.$theme.withValue((color, font)) {
                    SkyPainter.draw(scene, in: &context, size: geometry.size,
                                    showLabels: showLabels, transparent: glass)
                }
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
