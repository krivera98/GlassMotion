import SwiftUI
import WidgetKit

/// Plays frames on the Home Screen.
///
/// WidgetKit draws widgets as still snapshots, so ordinary SwiftUI animation does not run
/// there. The one thing that keeps moving is WidgetKit's clock-hand rotation (what analog
/// clock widgets use). Here every frame gets a mask: a thin slice of a huge circle whose
/// center is far below the widget. The slices turn once per loop, and each frame's slice
/// covers the widget for its share of the loop, so the frames take turns being visible.
///
/// The rotation is WidgetKit's clock-hand modifier (see ClockHandRotation below). It is not
/// documented by Apple, and the iOS 18 and 26 SDKs no longer declare it, so it is found at
/// run time. If a future iOS drops it, the widget shows the first frame instead.
struct AnimatedFramesView: View {
    let frames: [UIImage]
    /// Seconds for one loop.
    let period: TimeInterval
    let fill: Bool
    var look: WidgetLook = .color
    /// Starts the loop this many frames in, so copies of the same clip side by side differ.
    var phase: Int = 0

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ForEach(frames.indices, id: \.self) { index in
                    FrameView(image: frames[index], fill: fill, look: look)
                        .mask(
                            FrameSliceMask(
                                index: (index + frames.count - phase % frames.count) % frames.count,
                                count: frames.count,
                                period: period,
                                size: geometry.size
                            )
                        )
                }
            }
        }
    }
}

struct FrameSliceMask: View {
    let index: Int
    let count: Int
    let period: TimeInterval
    let size: CGSize

    var body: some View {
        let reach = max(size.width, size.height)
        // The farther the pivot, the straighter and faster the edge that sweeps across
        // the widget at each frame change: here it takes about 4% of a frame's time.
        let pivotDistance = reach * Double(count) * 4
        let length = pivotDistance + reach * 2
        let slice = 360.0 / Double(count)

        Slice(
            startDegrees: -Double(index + 1) * slice,
            sweepDegrees: slice,
            length: length
        )
        .fill(Color.black)
        .frame(width: length * 2, height: length * 2)
        .clockHandRotation(period: period)
        // Put the pivot straight below the widget's center.
        .position(x: size.width / 2, y: size.height / 2 + pivotDistance)
        .frame(width: size.width, height: size.height)
    }
}

/// A pie slice with its point at the center of its frame. Angles are clockwise from
/// 12 o'clock, the same direction a clock hand turns.
struct Slice: Shape {
    var startDegrees: Double
    var sweepDegrees: Double
    var length: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        // Drawn as a polygon so there is no doubt about which way the arc goes.
        let steps = max(2, Int(sweepDegrees / 3) + 1)
        var path = Path()
        path.move(to: center)
        for step in 0...steps {
            let degrees = startDegrees + sweepDegrees * Double(step) / Double(steps)
            let radians = degrees * .pi / 180
            path.addLine(to: CGPoint(
                x: center.x + length * sin(radians),
                y: center.y - length * cos(radians)
            ))
        }
        path.closeSubpath()
        return path
    }
}

/// WidgetKit's `_ClockHandRotationEffect`: the modifier that turns analog clock hands on the
/// Home Screen, and the only thing that keeps moving in a widget. Its declaration was
/// removed from the SDKs, but the type is still in iOS and can be decoded from JSON:
/// {"anchor": [x, y], "period": seconds per turn, "timeZone": {"identifier": "..."}}.
/// (Found with Tools/probe-clockhand.swift.)
enum ClockHandRotation {
    private static let modifierType: Any.Type? =
        _typeByName("9WidgetKit24_ClockHandRotationEffectV")

    static var isAvailable: Bool { modifier(period: 1) != nil }

    static func modifier(period: TimeInterval, anchor: UnitPoint = .center) -> (any ViewModifier)? {
        guard let type = modifierType as? any Decodable.Type,
              modifierType is any ViewModifier.Type else { return nil }
        let json: [String: Any] = [
            "anchor": [Double(anchor.x), Double(anchor.y)],
            "period": period,
            "timeZone": ["identifier": TimeZone.current.identifier],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: json) else { return nil }
        return (try? decode(type, from: data)) as? any ViewModifier
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> Any {
        try JSONDecoder().decode(type, from: data)
    }
}

extension View {
    /// Turns the view clockwise once every `period` seconds, like a clock hand, also on the
    /// Home Screen. Leaves the view still if iOS no longer has the modifier.
    @ViewBuilder
    func clockHandRotation(period: TimeInterval) -> some View {
        if let modifier = ClockHandRotation.modifier(period: period) {
            applying(modifier)
        } else {
            self
        }
    }

    private func applying<M: ViewModifier>(_ modifier: M) -> AnyView {
        AnyView(self.modifier(modifier))
    }
}
