import CoreGraphics
import Foundation

/// Basic shapes a quilter cuts. Each outline is drawn in a unit box, one unit tall for most shapes.
public enum ShapeKind: String, CaseIterable, Identifiable, Sendable {
    case square, rectangle, halfSquareTriangle, quarterSquareTriangle, flyingGoose, triangle
    case diamond, parallelogram, trapezoid, kite, hexagon, octagon, circle, star
    case quarterCircle, curvedCorner

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .square: "Square"
        case .rectangle: "Rectangle"
        case .halfSquareTriangle: "Half Square"
        case .quarterSquareTriangle: "Quarter Square"
        case .flyingGoose: "Goose"
        case .triangle: "Triangle"
        case .diamond: "Diamond"
        case .parallelogram: "Parallelogram"
        case .trapezoid: "Trapezoid"
        case .kite: "Kite"
        case .hexagon: "Hexagon"
        case .octagon: "Octagon"
        case .circle: "Circle"
        case .star: "Star"
        case .quarterCircle: "Quarter Circle"
        case .curvedCorner: "Curved Corner"
        }
    }

    public var unitPoints: [CGPoint] {
        let r3 = 3.0.squareRoot()
        switch self {
        case .square:
            return [p(0, 0), p(1, 0), p(1, 1), p(0, 1)]
        case .rectangle:
            return [p(0, 0), p(2, 0), p(2, 1), p(0, 1)]
        case .halfSquareTriangle:
            return [p(0, 0), p(1, 0), p(0, 1)]
        case .quarterSquareTriangle:
            return [p(0, 0), p(1, 0), p(0.5, 0.5)]
        case .flyingGoose:
            return [p(0, 1), p(1, 0), p(2, 1)]
        case .triangle:
            return [p(0, r3 / 2), p(0.5, 0), p(1, r3 / 2)]
        case .diamond:
            let w = 1 / r3
            return [p(w / 2, 0), p(w, 0.5), p(w / 2, 1), p(0, 0.5)]
        case .parallelogram:
            return [p(0.5, 0), p(2, 0), p(1.5, 1), p(0, 1)]
        case .trapezoid:
            return [p(0.5, 0), p(1.5, 0), p(2, 1), p(0, 1)]
        case .kite:
            return [p(0.5, 0), p(1, 0.35), p(0.5, 1), p(0, 0.35)]
        case .hexagon:
            return regular(sides: 6, start: 0)
        case .octagon:
            return regular(sides: 8, start: .pi / 8)
        case .circle:
            return regular(sides: 40, start: 0)
        case .star:
            return (0..<10).map { i in
                let a = -Double.pi / 2 + Double(i) * .pi / 5
                let r = i.isMultiple(of: 2) ? 0.5 : 0.2
                return p(0.5 + r * cos(a), 0.5 + r * sin(a))
            }
        case .quarterCircle:
            return [p(0, 0)] + Geometry.arc(center: .zero, radius: 1, from: 0, to: .pi / 2, segments: 16)
        case .curvedCorner:
            let arc = Geometry.arc(center: .zero, radius: 0.75, from: .pi / 2, to: 0, segments: 16)
            return [p(0.75, 0), p(1, 0), p(1, 1), p(0, 1)] + arc.dropLast()
        }
    }

    /// The outline scaled by `size` (inches per unit) and centred on `center`.
    public func points(size: Double, center: CGPoint) -> [CGPoint] {
        let pts = unitPoints
        let b = Geometry.bounds(pts)
        return pts.map {
            Geometry.tidy(CGPoint(x: Double(center.x) + Double($0.x - b.midX) * size,
                                  y: Double(center.y) + Double($0.y - b.midY) * size))
        }
    }

    private func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    private func regular(sides: Int, start: Double) -> [CGPoint] {
        (0..<sides).map { i in
            let a = start + Double(i) * 2 * .pi / Double(sides)
            return p(0.5 + 0.5 * cos(a), 0.5 + 0.5 * sin(a))
        }
    }
}

/// Traditional blocks built from the shapes above.
public enum BlockKind: String, CaseIterable, Identifiable, Sendable {
    case fourPatch, ninePatch, halfSquareTriangles, pinwheel, flyingGeese, squareInSquare, ohioStar, logCabin

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fourPatch: "Four Patch"
        case .ninePatch: "Nine Patch"
        case .halfSquareTriangles: "Half Square Triangles"
        case .pinwheel: "Pinwheel"
        case .flyingGeese: "Flying Geese"
        case .squareInSquare: "Square in a Square"
        case .ohioStar: "Ohio Star"
        case .logCabin: "Log Cabin"
        }
    }

    /// Pieces in a 1×1 block, each with an index into the block palette.
    public var unitPieces: [(points: [CGPoint], fabric: Int)] {
        switch self {
        case .fourPatch:
            return grid(2) { r, c in (r + c).isMultiple(of: 2) ? 1 : 0 }
        case .ninePatch:
            return grid(3) { r, c in (r + c).isMultiple(of: 2) ? 1 : 0 }
        case .halfSquareTriangles:
            var out: [([CGPoint], Int)] = []
            for r in 0..<2 {
                for c in 0..<2 {
                    let x0 = Double(c) / 2, y0 = Double(r) / 2, x1 = x0 + 0.5, y1 = y0 + 0.5
                    out.append(([p(x0, y0), p(x1, y0), p(x0, y1)], 1))
                    out.append(([p(x1, y0), p(x1, y1), p(x0, y1)], 0))
                }
            }
            return out
        case .pinwheel:
            let cell: [([CGPoint], Int)] = [
                ([p(0, 0), p(0.5, 0), p(0.5, 0.5)], 2),
                ([p(0, 0), p(0.5, 0.5), p(0, 0.5)], 0),
            ]
            return turned(cell, times: 4)
        case .flyingGeese:
            return (0..<4).flatMap { i -> [([CGPoint], Int)] in
                let y0 = Double(i) / 4, y1 = y0 + 0.25
                return [
                    ([p(0, y1), p(0.5, y0), p(1, y1)], 1),
                    ([p(0, y0), p(0.5, y0), p(0, y1)], 0),
                    ([p(0.5, y0), p(1, y0), p(1, y1)], 0),
                ]
            }
        case .squareInSquare:
            return [
                ([p(0.5, 0), p(1, 0.5), p(0.5, 1), p(0, 0.5)], 2),
                ([p(0, 0), p(0.5, 0), p(0, 0.5)], 0),
                ([p(0.5, 0), p(1, 0), p(1, 0.5)], 0),
                ([p(1, 0.5), p(1, 1), p(0.5, 1)], 0),
                ([p(0, 0.5), p(0.5, 1), p(0, 1)], 0),
            ]
        case .ohioStar:
            let t = 1.0 / 3
            let m = p(t * 1.5, t * 0.5)
            let edge: [([CGPoint], Int)] = [
                ([p(t, 0), p(2 * t, 0), m], 0),
                ([p(2 * t, 0), p(2 * t, t), m], 1),
                ([p(2 * t, t), p(t, t), m], 0),
                ([p(t, t), p(t, 0), m], 1),
                ([p(0, 0), p(t, 0), p(t, t), p(0, t)], 0),
            ]
            return turned(edge, times: 4) + [([p(t, t), p(2 * t, t), p(2 * t, 2 * t), p(t, 2 * t)], 2)]
        case .logCabin:
            let u = 1.0 / 7
            var r = (minX: 3.0, minY: 3.0, maxX: 4.0, maxY: 4.0)
            var out: [([CGPoint], Int)] = [(rect(r.minX * u, r.minY * u, r.maxX * u, r.maxY * u), 2)]
            for i in 0..<12 {
                let light = i % 4 < 2
                let even = (i / 4).isMultiple(of: 2)
                let fabric = light ? (even ? 0 : 3) : (even ? 1 : 4)
                switch i % 4 {
                case 0:
                    out.append((rect(r.maxX * u, r.minY * u, (r.maxX + 1) * u, r.maxY * u), fabric))
                    r.maxX += 1
                case 1:
                    out.append((rect(r.minX * u, r.maxY * u, r.maxX * u, (r.maxY + 1) * u), fabric))
                    r.maxY += 1
                case 2:
                    out.append((rect((r.minX - 1) * u, r.minY * u, r.minX * u, r.maxY * u), fabric))
                    r.minX -= 1
                default:
                    out.append((rect(r.minX * u, (r.minY - 1) * u, r.maxX * u, r.minY * u), fabric))
                    r.minY -= 1
                }
            }
            return out
        }
    }

    /// Real pieces for a block of side `size`, top-left at `origin`.
    public func pieces(origin: CGPoint, size: Double, fabrics: [Fabric] = Fabric.blockPalette) -> [Piece] {
        unitPieces.map { item in
            Piece(
                points: item.points.map {
                    Geometry.tidy(CGPoint(x: Double(origin.x) + Double($0.x) * size, y: Double(origin.y) + Double($0.y) * size))
                },
                fabric: fabrics.isEmpty ? .standard : fabrics[item.fabric % fabrics.count]
            )
        }
    }

    private func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    private func rect(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> [CGPoint] {
        [p(x0, y0), p(x1, y0), p(x1, y1), p(x0, y1)]
    }

    private func grid(_ n: Int, fabric: (Int, Int) -> Int) -> [([CGPoint], Int)] {
        var out: [([CGPoint], Int)] = []
        let s = 1 / Double(n)
        for r in 0..<n {
            for c in 0..<n {
                out.append((rect(Double(c) * s, Double(r) * s, Double(c + 1) * s, Double(r + 1) * s), fabric(r, c)))
            }
        }
        return out
    }

    /// Copies pieces turned a quarter at a time about the block centre.
    private func turned(_ pieces: [([CGPoint], Int)], times: Int) -> [([CGPoint], Int)] {
        (0..<times).flatMap { k in
            pieces.map { item in
                (item.0.map { point in
                    var q = point
                    for _ in 0..<k { q = CGPoint(x: 1 - q.y, y: q.x) }
                    return q
                }, item.1)
            }
        }
    }
}
