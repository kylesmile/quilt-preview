import CoreGraphics
import Foundation

/// Polygon helpers. All polygons are closed implicitly (last point joins the first).
public enum Geometry {
    public static func signedArea(_ points: [CGPoint]) -> Double {
        guard points.count > 2 else { return 0 }
        var sum = 0.0
        for i in points.indices {
            let a = points[i]
            let b = points[(i + 1) % points.count]
            sum += Double(a.x * b.y - b.x * a.y)
        }
        return sum / 2
    }

    public static func area(_ points: [CGPoint]) -> Double { abs(signedArea(points)) }

    public static func centroid(_ points: [CGPoint]) -> CGPoint {
        guard !points.isEmpty else { return .zero }
        let a = signedArea(points)
        if abs(a) < 1e-12 {
            let n = Double(points.count)
            let sx = points.reduce(0.0) { $0 + Double($1.x) }
            let sy = points.reduce(0.0) { $0 + Double($1.y) }
            return CGPoint(x: sx / n, y: sy / n)
        }
        var cx = 0.0
        var cy = 0.0
        for i in points.indices {
            let p = points[i]
            let q = points[(i + 1) % points.count]
            let cross = Double(p.x * q.y - q.x * p.y)
            cx += Double(p.x + q.x) * cross
            cy += Double(p.y + q.y) * cross
        }
        return CGPoint(x: cx / (6 * a), y: cy / (6 * a))
    }

    public static func bounds(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .null }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points.dropFirst() {
            minX = min(minX, p.x)
            maxX = max(maxX, p.x)
            minY = min(minY, p.y)
            maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Even-odd point-in-polygon test.
    public static func contains(_ polygon: [CGPoint], _ point: CGPoint) -> Bool {
        guard polygon.count > 2 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in polygon.indices {
            let a = polygon[i]
            let b = polygon[j]
            if (a.y > point.y) != (b.y > point.y) {
                let x = (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x
                if point.x < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    public static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        hypot(Double(a.x - b.x), Double(a.y - b.y))
    }

    /// Distance from `p` to segment `a`–`b`, and where along the segment (0...1) the nearest point lies.
    public static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> (distance: Double, t: Double) {
        let dx = Double(b.x - a.x)
        let dy = Double(b.y - a.y)
        let len2 = dx * dx + dy * dy
        var t = len2 > 0 ? (Double(p.x - a.x) * dx + Double(p.y - a.y) * dy) / len2 : 0
        t = min(1, max(0, t))
        let q = CGPoint(x: Double(a.x) + t * dx, y: Double(a.y) + t * dy)
        return (distance(p, q), t)
    }

    /// Douglas–Peucker simplification of an open polyline. Keeps both end points.
    public static func simplifyOpen(_ points: [CGPoint], tolerance: Double) -> [CGPoint] {
        guard points.count > 2 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack = [(0, points.count - 1)]
        while let (s, e) = stack.popLast() {
            guard e > s + 1 else { continue }
            var maxD = 0.0
            var index = -1
            for i in (s + 1)..<e {
                let d = distance(from: points[i], toSegment: points[s], points[e]).distance
                if d > maxD {
                    maxD = d
                    index = i
                }
            }
            if maxD > tolerance, index >= 0 {
                keep[index] = true
                stack.append((s, index))
                stack.append((index, e))
            }
        }
        return points.indices.compactMap { keep[$0] ? points[$0] : nil }
    }

    /// Indices of the points Douglas–Peucker keeps in a closed polygon, in order.
    public static func simplifyClosedIndices(_ points: [CGPoint], tolerance: Double) -> [Int] {
        guard points.count > 3 else { return Array(points.indices) }
        var far = 0
        var farD = -1.0
        for i in points.indices {
            let d = distance(points[0], points[i])
            if d > farD {
                farD = d
                far = i
            }
        }
        guard far > 0 else { return [0] }
        func keep(_ range: [Int]) -> [Int] {
            let pts = range.map { points[$0] }
            var kept = [Bool](repeating: false, count: pts.count)
            kept[0] = true
            kept[pts.count - 1] = true
            var stack = [(0, pts.count - 1)]
            while let (s, e) = stack.popLast() {
                guard e > s + 1 else { continue }
                var maxD = 0.0
                var index = -1
                for i in (s + 1)..<e {
                    let d = distance(from: pts[i], toSegment: pts[s], pts[e]).distance
                    if d > maxD {
                        maxD = d
                        index = i
                    }
                }
                if maxD > tolerance, index >= 0 {
                    kept[index] = true
                    stack.append((s, index))
                    stack.append((index, e))
                }
            }
            return range.indices.filter { kept[$0] }.map { range[$0] }
        }
        let first = keep(Array(0...far))
        let second = keep(Array(far..<points.count) + [0])
        var result = first + second.dropFirst().dropLast()
        if result.count > 3 {
            let d = distance(from: points[result[0]], toSegment: points[result[result.count - 1]], points[result[1]]).distance
            if d <= tolerance { result.removeFirst() }
        }
        return result
    }

    /// Simplifies a closed outline traced from pixels, then places each corner where the
    /// best-fit lines of its two edges cross. Pixel staircases zigzag about the true edge, so
    /// fitting lines finds corners to within a fraction of a pixel.
    public static func fittedCorners(_ outline: [CGPoint], tolerance: Double) -> [CGPoint] {
        let kept = simplifyClosedIndices(outline, tolerance: tolerance)
        guard kept.count >= 3 else { return kept.map { outline[$0] } }
        let n = outline.count
        // Best-fit line (point and unit direction) through each edge's traced points.
        let lines: [(point: CGPoint, dir: CGVector)] = kept.indices.map { k in
            let a = kept[k]
            let b = kept[(k + 1) % kept.count]
            var pts: [CGPoint] = []
            var i = a
            while true {
                pts.append(outline[i])
                if i == b { break }
                i = (i + 1) % n
            }
            let chord = CGVector(dx: outline[b].x - outline[a].x, dy: outline[b].y - outline[a].y)
            let chordLength = max(hypot(chord.dx, chord.dy), 1e-9)
            let fallback = (outline[a], CGVector(dx: chord.dx / chordLength, dy: chord.dy / chordLength))
            guard pts.count >= 4 else { return fallback }
            let cx = pts.reduce(0.0) { $0 + Double($1.x) } / Double(pts.count)
            let cy = pts.reduce(0.0) { $0 + Double($1.y) } / Double(pts.count)
            var sxx = 0.0, sxy = 0.0, syy = 0.0
            for p in pts {
                let dx = Double(p.x) - cx
                let dy = Double(p.y) - cy
                sxx += dx * dx
                sxy += dx * dy
                syy += dy * dy
            }
            let angle = 0.5 * atan2(2 * sxy, sxx - syy)
            var dir = CGVector(dx: cos(angle), dy: sin(angle))
            if dir.dx * chord.dx + dir.dy * chord.dy < 0 { dir = CGVector(dx: -dir.dx, dy: -dir.dy) }
            return (CGPoint(x: cx, y: cy), dir)
        }
        return kept.indices.map { k in
            let original = outline[kept[k]]
            let l1 = lines[(k + kept.count - 1) % kept.count]
            let l2 = lines[k]
            let cross = Double(l1.dir.dx * l2.dir.dy - l1.dir.dy * l2.dir.dx)
            // Nearly parallel edges have no reliable crossing.
            guard abs(cross) > 0.15 else { return original }
            let dx = Double(l2.point.x - l1.point.x)
            let dy = Double(l2.point.y - l1.point.y)
            let t = (dx * Double(l2.dir.dy) - dy * Double(l2.dir.dx)) / cross
            let corner = CGPoint(x: Double(l1.point.x) + t * Double(l1.dir.dx), y: Double(l1.point.y) + t * Double(l1.dir.dy))
            return distance(corner, original) <= tolerance * 2 ? corner : original
        }
    }

    /// Douglas–Peucker simplification of a closed polygon.
    public static func simplifyClosed(_ points: [CGPoint], tolerance: Double) -> [CGPoint] {
        guard points.count > 3 else { return points }
        var far = 0
        var farD = -1.0
        for i in points.indices {
            let d = distance(points[0], points[i])
            if d > farD {
                farD = d
                far = i
            }
        }
        guard far > 0 else { return [points[0]] }
        let first = simplifyOpen(Array(points[0...far]), tolerance: tolerance)
        let second = simplifyOpen(Array(points[far...]) + [points[0]], tolerance: tolerance)
        var result = first + second.dropFirst().dropLast()
        if result.count > 3 {
            let d = distance(from: result[0], toSegment: result[result.count - 1], result[1]).distance
            if d <= tolerance { result.removeFirst() }
        }
        return result
    }

    /// Folds away edges shorter than `minLength`, dropping whichever end changes the outline least.
    public static func removeShortEdges(_ points: [CGPoint], minLength: Double) -> [CGPoint] {
        var pts = points
        while pts.count > 3 {
            var shortest = -1
            var shortestLength = minLength
            for i in pts.indices {
                let d = distance(pts[i], pts[(i + 1) % pts.count])
                if d < shortestLength {
                    shortestLength = d
                    shortest = i
                }
            }
            guard shortest >= 0 else { break }
            let n = pts.count
            func cost(_ i: Int) -> Double {
                area([pts[(i + n - 1) % n], pts[i], pts[(i + 1) % n]])
            }
            let a = shortest
            let b = (shortest + 1) % n
            // A short edge is often a blunted point: extend the edges either side until they
            // meet, if they do so nearby. Otherwise drop whichever end matters least.
            if let tip = intersection(pts[(a + n - 1) % n], pts[a], pts[b], pts[(b + 1) % n]),
               distance(tip, CGPoint(x: (pts[a].x + pts[b].x) / 2, y: (pts[a].y + pts[b].y) / 2)) <= minLength * 1.5 {
                pts[a] = tip
                pts.remove(at: b)
            } else {
                pts.remove(at: cost(a) <= cost(b) ? a : b)
            }
        }
        return pts
    }

    /// Where the line through `p1`, `p2` crosses the line through `q1`, `q2`, unless they're
    /// nearly parallel.
    public static func intersection(_ p1: CGPoint, _ p2: CGPoint, _ q1: CGPoint, _ q2: CGPoint) -> CGPoint? {
        let d1 = CGVector(dx: p2.x - p1.x, dy: p2.y - p1.y)
        let d2 = CGVector(dx: q2.x - q1.x, dy: q2.y - q1.y)
        let l1 = hypot(d1.dx, d1.dy)
        let l2 = hypot(d2.dx, d2.dy)
        guard l1 > 1e-9, l2 > 1e-9 else { return nil }
        let cross = Double(d1.dx * d2.dy - d1.dy * d2.dx)
        guard abs(cross) / Double(l1 * l2) > 0.15 else { return nil }
        let t = Double((q1.x - p1.x) * d2.dy - (q1.y - p1.y) * d2.dx) / cross
        return CGPoint(x: Double(p1.x) + t * Double(d1.dx), y: Double(p1.y) + t * Double(d1.dy))
    }

    /// Convex hull (Andrew's monotone chain).
    public static func convexHull(_ points: [CGPoint]) -> [CGPoint] {
        let pts = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard pts.count > 2 else { return pts }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Double {
            Double((a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x))
        }
        var lower: [CGPoint] = []
        for p in pts {
            while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
            lower.append(p)
        }
        var upper: [CGPoint] = []
        for p in pts.reversed() {
            while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    public static func path(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard points.count > 1 else { return path }
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    /// Rounds away floating-point dust (e.g. after a 90° turn).
    public static func tidy(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x * 10_000).rounded() / 10_000, y: (p.y * 10_000).rounded() / 10_000)
    }

    /// Points along a circular arc, both ends included. Angles in radians, y pointing down.
    public static func arc(center: CGPoint, radius: Double, from start: Double, to end: Double, segments: Int) -> [CGPoint] {
        (0...segments).map { i in
            let a = start + (end - start) * Double(i) / Double(segments)
            return CGPoint(x: Double(center.x) + radius * cos(a), y: Double(center.y) + radius * sin(a))
        }
    }

    public static func snap(_ p: CGPoint, toGrid size: Double) -> CGPoint {
        guard size > 0 else { return p }
        return CGPoint(x: (Double(p.x) / size).rounded() * size, y: (Double(p.y) / size).rounded() * size)
    }
}
