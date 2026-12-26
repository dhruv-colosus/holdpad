import CoreGraphics
import Foundation

/// What a new install comes with. Shape ids are fixed so templates can refer to them.
public enum Starter {
    public static let circle = UUID(uuidString: "C1C1E000-0000-4000-8000-000000000001")!
    public static let tick = UUID(uuidString: "C1C1E000-0000-4000-8000-000000000002")!
    public static let zed = UUID(uuidString: "C1C1E000-0000-4000-8000-000000000003")!

    public static var shapes: [PadShape] {
        [
            PadShape(id: circle, name: "Circle", samples: [ellipse(1), ellipse(0.8), ellipse(1.25)]),
            PadShape(id: tick, name: "Tick", samples: [
                line([(0, 0.4), (0.3, 0), (1, 1)]), line([(0, 0.35), (0.25, 0), (0.85, 0.75)]),
                line([(0, 0.5), (0.35, 0), (1, 0.8)]),
            ]),
            PadShape(id: zed, name: "Z", samples: [
                line([(0, 1), (1, 1), (0, 0), (1, 0)]), line([(0, 0.8), (1, 0.8), (0, 0), (1, 0)]),
                line([(0, 1), (0.75, 1), (0, 0), (0.75, 0)]),
            ]),
        ]
    }

    public static var shapeActions: [UUID: PadAction] {
        [circle: .system(.missionControl), tick: .system(.spotlight), zed: .system(.undo)]
    }

    public static var layout: PadLayout {
        var layout = PadLayout(name: "Everything", buttons: [
            PadButton(.system(.previousTrack)), PadButton(.system(.playPause), weight: 1.6), PadButton(.system(.nextTrack)),
        ])
        layout.shapeActions = shapeActions
        return layout
    }

    static func line(_ corners: [(CGFloat, CGFloat)]) -> [CGPoint] {
        var points: [CGPoint] = []
        for (a, b) in zip(corners, corners.dropFirst()) {
            for i in 0..<16 {
                let t = CGFloat(i) / 16
                points.append(CGPoint(x: a.0 + (b.0 - a.0) * t, y: a.1 + (b.1 - a.1) * t))
            }
        }
        return points + [CGPoint(x: corners.last!.0, y: corners.last!.1)]
    }

    static func ellipse(_ width: CGFloat) -> [CGPoint] {
        (0...48).map { i in
            let a = CGFloat(i) / 48 * 2 * .pi + .pi / 2
            return CGPoint(x: 0.5 * width * cos(a), y: 0.5 * sin(a))
        }
    }
}
