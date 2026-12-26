import CoreGraphics
import Foundation

/// Compares a stroke with the shapes the user taught, and would rather say nothing than guess.
///
/// Strokes are resampled to evenly spaced points, centred and scaled, then compared point by point.
/// Direction matters for open strokes (swipe up isn't swipe down); closed ones, like a circle,
/// may start anywhere and go either way.
public enum Recognizer {
    public static let aspect: CGFloat = 1.6
    static let count = 48
    /// Mean distance between matching points, where the shape's longer side is 1.
    static let accept = 0.115, margin = 0.02, tooClose = 0.085
    static let smallest = 0.12

    /// Pad coordinates to square ones.
    public static func square(_ stroke: [CGPoint]) -> [CGPoint] {
        stroke.map { CGPoint(x: $0.x * aspect, y: $0.y) }
    }

    struct Path { var points: [CGPoint]; var gap: Double; var turnsBack: Bool }

    static func prepare(_ stroke: [CGPoint]) -> Path? {
        guard stroke.count >= 2 else { return nil }
        let xs = stroke.map(\.x), ys = stroke.map(\.y)
        let size = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!)
        guard size > smallest else { return nil }
        var points = resample(stroke)
        let cx = points.map(\.x).reduce(0, +) / CGFloat(count), cy = points.map(\.y).reduce(0, +) / CGFloat(count)
        points = points.map { CGPoint(x: ($0.x - cx) / size, y: ($0.y - cy) / size) }
        let length = zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) }
        let gap = hypot(points[0].x - points[count - 1].x, points[0].y - points[count - 1].y)
        return Path(points: points, gap: gap, turnsBack: length > 2.2)
    }

    static func resample(_ stroke: [CGPoint]) -> [CGPoint] {
        var lengths: [CGFloat] = [0]
        for (a, b) in zip(stroke, stroke.dropFirst()) { lengths.append(lengths.last! + hypot(b.x - a.x, b.y - a.y)) }
        let total = lengths.last!
        var out: [CGPoint] = [], segment = 1
        for i in 0..<count {
            let target = total * CGFloat(i) / CGFloat(count - 1)
            while segment < stroke.count - 1, lengths[segment] < target { segment += 1 }
            let span = lengths[segment] - lengths[segment - 1]
            let t = span > 0 ? min(max((target - lengths[segment - 1]) / span, 0), 1) : 0
            let a = stroke[segment - 1], b = stroke[segment]
            out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        return out
    }

    static func distance(_ a: Path, _ b: Path) -> Double {
        let closed = a.turnsBack && b.turnsBack && min(a.gap, b.gap) < 0.3 && max(a.gap, b.gap) < 0.5
        var best = Double.infinity
        for degrees in stride(from: -16.0, through: 16, by: 8) {
            let s = sin(degrees * .pi / 180), c = cos(degrees * .pi / 180)
            let turned = a.points.map { CGPoint(x: $0.x * c - $0.y * s, y: $0.x * s + $0.y * c) }
            best = min(best, mean(turned, b.points, shift: 0, reversed: false))
            guard closed else { continue }
            for shift in stride(from: 0, to: count, by: 2) {
                best = min(best, mean(turned, b.points, shift: shift, reversed: false),
                           mean(turned, b.points, shift: shift, reversed: true))
            }
        }
        return best
    }

    private static func mean(_ a: [CGPoint], _ b: [CGPoint], shift: Int, reversed: Bool) -> Double {
        var sum = 0.0
        for i in 0..<count {
            let j = reversed ? (shift - i + count) % count : (i + shift) % count
            sum += hypot(a[i].x - b[j].x, a[i].y - b[j].y)
        }
        return sum / Double(count)
    }

    static func distance(_ path: Path, to shape: PadShape) -> Double {
        shape.samples.compactMap(prepare).map { distance(path, $0) }.min() ?? .infinity
    }

    /// `stroke` is in square coordinates.
    public static func match(_ stroke: [CGPoint], in shapes: [PadShape]) -> PadShape? {
        guard let path = prepare(stroke) else { return nil }
        let ranked = shapes.map { ($0, distance(path, to: $0)) }.sorted { $0.1 < $1.1 }
        guard let best = ranked.first, best.1 < accept else { return nil }
        if ranked.count > 1, ranked[1].1 - best.1 < margin { return nil }
        return best.0
    }

    /// An existing shape that would be hard to tell from these samples.
    public static func conflict(_ samples: [[CGPoint]], in shapes: [PadShape]) -> PadShape? {
        let paths = samples.compactMap(prepare)
        return shapes.first { shape in paths.contains { distance($0, to: shape) < tooClose } }
    }

    /// The examples of one shape should look like each other.
    public static func isConsistent(_ stroke: [CGPoint], with samples: [[CGPoint]]) -> Bool {
        guard let path = prepare(stroke) else { return false }
        return samples.compactMap(prepare).allSatisfy { distance(path, $0) < accept * 1.35 }
    }
}
