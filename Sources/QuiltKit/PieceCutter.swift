import CoreGraphics
import Foundation

/// Cuts and joins piece outlines.
///
/// Pieces can't have holes, so whenever a result would wrap around a hole it is cut in two
/// straight across the hole, the way a quilter would piece around it.
public enum PieceCutter {
    /// Splits an outline along the infinite line through `a` and `b`.
    /// Returns one outline when the line misses it, two or more when it crosses.
    public static func split(_ outline: [CGPoint], along a: CGPoint, _ b: CGPoint) -> [[CGPoint]] {
        guard let (left, right) = halfPlanes(a, b, covering: Geometry.bounds(outline)) else { return [outline] }
        let path = Geometry.path(outline)
        let parts = outlines(of: path.intersection(left)) + outlines(of: path.intersection(right))
        return parts.isEmpty ? [outline] : parts
    }

    /// Cuts `cutter`'s shape out of `outline`. Returns what is left: nothing if the cutter covers it,
    /// the outline unchanged if they don't overlap.
    public static func subtract(_ cutter: [CGPoint], from outline: [CGPoint]) -> [[CGPoint]] {
        outlines(of: Geometry.path(outline).subtracting(Geometry.path(cutter)))
    }

    /// Whether two outlines share some area (not just an edge or corner).
    public static func overlap(_ a: [CGPoint], _ b: [CGPoint]) -> Bool {
        let common = outlines(of: Geometry.path(a).intersection(Geometry.path(b)))
        return common.reduce(0) { $0 + Geometry.area($1) } > 1e-4
    }

    /// Joins outlines into one. Returns `nil` unless they touch along an edge or overlap.
    public static func union(_ outlines: [[CGPoint]]) -> [[CGPoint]]? {
        guard var path = outlines.first.map(Geometry.path) else { return nil }
        for outline in outlines.dropFirst() {
            path = path.union(Geometry.path(outline))
        }
        let result = Self.outlines(of: path)
        // A ring (joined around a hole) comes back as two halves; that still counts as joined.
        let wholeArea = result.reduce(0) { $0 + Geometry.area($1) }
        guard !result.isEmpty, path.componentsSeparated().count == 1, wholeArea > 0 else { return nil }
        return result
    }

    /// Whether the segment from `a` to `b` enters the outline.
    public static func crosses(_ outline: [CGPoint], from a: CGPoint, to b: CGPoint) -> Bool {
        if Geometry.contains(outline, a) || Geometry.contains(outline, b) { return true }
        for i in outline.indices where segmentsIntersect(a, b, outline[i], outline[(i + 1) % outline.count]) {
            return true
        }
        return false
    }

    // MARK: Paths to outlines

    /// Turns a path into hole-free outlines: one per separate area, with areas that wrap
    /// around holes cut straight across each hole.
    static func outlines(of path: CGPath, depth: Int = 0) -> [[CGPoint]] {
        var result: [[CGPoint]] = []
        for component in path.componentsSeparated(using: .evenOdd) {
            let loops = subpaths(of: component).map(clean).filter { $0.count >= 3 && Geometry.area($0) > 1e-5 }
            guard let outer = loops.max(by: { Geometry.area($0) < Geometry.area($1) }) else { continue }
            let holes = loops.filter { $0 != outer }
            if let hole = holes.first, depth < 8 {
                // Cut straight across the hole's middle, then sort out each half.
                let c = Geometry.centroid(hole)
                let b = Geometry.bounds(hole)
                let across = b.width >= b.height
                    ? (CGPoint(x: c.x - 1, y: c.y), CGPoint(x: c.x + 1, y: c.y))
                    : (CGPoint(x: c.x, y: c.y - 1), CGPoint(x: c.x, y: c.y + 1))
                if let (left, right) = halfPlanes(across.0, across.1, covering: Geometry.bounds(outer)) {
                    result += outlines(of: component.intersection(left, using: .evenOdd), depth: depth + 1)
                    result += outlines(of: component.intersection(right, using: .evenOdd), depth: depth + 1)
                    continue
                }
            }
            result.append(outer)
        }
        return result
    }

    /// The closed loops of a path, curves flattened.
    static func subpaths(of path: CGPath) -> [[CGPoint]] {
        var loops: [[CGPoint]] = []
        var current: [CGPoint] = []
        path.applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint:
                if current.count > 2 { loops.append(current) }
                current = [e.points[0]]
            case .addLineToPoint:
                current.append(e.points[0])
            case .addQuadCurveToPoint:
                let start = current.last ?? e.points[1]
                for i in 1...8 {
                    let t = Double(i) / 8
                    let x = (1 - t) * (1 - t) * start.x + 2 * (1 - t) * t * e.points[0].x + t * t * e.points[1].x
                    let y = (1 - t) * (1 - t) * start.y + 2 * (1 - t) * t * e.points[0].y + t * t * e.points[1].y
                    current.append(CGPoint(x: x, y: y))
                }
            case .addCurveToPoint:
                let start = current.last ?? e.points[2]
                for i in 1...8 {
                    let t = Double(i) / 8
                    let u = 1 - t
                    let x = u * u * u * start.x + 3 * u * u * t * e.points[0].x + 3 * u * t * t * e.points[1].x + t * t * t * e.points[2].x
                    let y = u * u * u * start.y + 3 * u * u * t * e.points[0].y + 3 * u * t * t * e.points[1].y + t * t * t * e.points[2].y
                    current.append(CGPoint(x: x, y: y))
                }
            case .closeSubpath:
                if current.count > 2 { loops.append(current) }
                current = []
            @unknown default:
                break
            }
        }
        if current.count > 2 { loops.append(current) }
        return loops
    }

    /// Rounds away floating-point dust and drops repeated and in-line corners.
    static func clean(_ loop: [CGPoint]) -> [CGPoint] {
        var pts: [CGPoint] = []
        for p in loop.map(Geometry.tidy) where pts.last.map({ Geometry.distance($0, p) > 1e-4 }) ?? true {
            pts.append(p)
        }
        while pts.count > 1, let first = pts.first, let last = pts.last, Geometry.distance(first, last) <= 1e-4 {
            pts.removeLast()
        }
        var changed = true
        while changed, pts.count > 3 {
            changed = false
            for i in pts.indices {
                let prev = pts[(i + pts.count - 1) % pts.count]
                let next = pts[(i + 1) % pts.count]
                if Geometry.distance(from: pts[i], toSegment: prev, next).distance < 1e-4 {
                    pts.remove(at: i)
                    changed = true
                    break
                }
            }
        }
        return pts
    }

    /// Two rectangles, one each side of the line through `a` and `b`, big enough to cover `area`.
    /// Kept no bigger than needed, since path operations lose precision far from the origin.
    static func halfPlanes(_ a: CGPoint, _ b: CGPoint, covering area: CGRect) -> (CGPath, CGPath)? {
        let dx = Double(b.x - a.x)
        let dy = Double(b.y - a.y)
        let length = hypot(dx, dy)
        guard length > 1e-9 else { return nil }
        let corners = [
            CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY),
            CGPoint(x: area.minX, y: area.maxY), CGPoint(x: area.maxX, y: area.maxY),
        ]
        let reach = (corners.map { Geometry.distance($0, a) }.max() ?? 1) * 2 + 1
        let d = CGPoint(x: dx / length * reach, y: dy / length * reach)
        let n = CGPoint(x: -d.y, y: d.x)
        func quad(_ side: Double) -> CGPath {
            Geometry.path([
                CGPoint(x: a.x - d.x, y: a.y - d.y),
                CGPoint(x: a.x + d.x, y: a.y + d.y),
                CGPoint(x: a.x + d.x + side * n.x, y: a.y + d.y + side * n.y),
                CGPoint(x: a.x - d.x + side * n.x, y: a.y - d.y + side * n.y),
            ])
        }
        return (quad(1), quad(-1))
    }

    static func segmentsIntersect(_ p1: CGPoint, _ p2: CGPoint, _ q1: CGPoint, _ q2: CGPoint) -> Bool {
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Double {
            Double((a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x))
        }
        let d1 = cross(q1, q2, p1)
        let d2 = cross(q1, q2, p2)
        let d3 = cross(p1, p2, q1)
        let d4 = cross(p1, p2, q2)
        return ((d1 > 0) != (d2 > 0)) && ((d3 > 0) != (d4 > 0))
    }
}
