import CoreGraphics
import Testing
@testable import QuiltKit

@Suite("PieceCutter")
struct PieceCutterTests {
    static func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> [CGPoint] {
        [CGPoint(x: x, y: y), CGPoint(x: x + w, y: y), CGPoint(x: x + w, y: y + h), CGPoint(x: x, y: y + h)]
    }

    static func totalArea(_ outlines: [[CGPoint]]) -> Double {
        outlines.reduce(0) { $0 + Geometry.area($1) }
    }

    @Suite("split")
    struct Split {
        @Test("cuts a square corner to corner into two triangles") func diagonal() {
            let parts = PieceCutter.split(square, along: CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10))
            #expect(parts.count == 2)
            #expect(parts.allSatisfy { $0.count == 3 && abs(Geometry.area($0) - 50) < 1e-3 })
        }

        @Test("cuts a U shape across both arms into three pieces") func concave() {
            let u = [
                CGPoint(x: 0, y: 0), CGPoint(x: 3, y: 0), CGPoint(x: 3, y: 7), CGPoint(x: 7, y: 7),
                CGPoint(x: 7, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 0, y: 10),
            ]
            let parts = PieceCutter.split(u, along: CGPoint(x: 0, y: 4), CGPoint(x: 1, y: 4))
            #expect(parts.count == 3)
            #expect(abs(totalArea(parts) - Geometry.area(u)) < 1e-3)
        }

        @Test("leaves the outline alone when the line misses") func miss() {
            let parts = PieceCutter.split(square, along: CGPoint(x: 20, y: 0), CGPoint(x: 20, y: 1))
            #expect(parts.count == 1)
            #expect(abs(Geometry.area(parts[0]) - 100) < 1e-3)
        }
    }

    @Suite("subtract")
    struct Subtract {
        @Test("cuts a corner off") func corner() {
            let parts = PieceCutter.subtract(rect(5, 5, 10, 10), from: square)
            #expect(parts.count == 1)
            #expect(parts[0].count == 6)
            #expect(abs(Geometry.area(parts[0]) - 75) < 1e-3)
        }

        @Test("splits a piece in two around a shape cut from its middle") func hole() {
            let parts = PieceCutter.subtract(rect(3, 3, 4, 4), from: square)
            #expect(parts.count == 2)
            #expect(abs(totalArea(parts) - 84) < 1e-3)
        }

        @Test("leaves nothing when the cutter covers the piece") func covered() {
            #expect(PieceCutter.subtract(rect(-1, -1, 12, 12), from: square).isEmpty)
        }
    }

    @Suite("union")
    struct Union {
        @Test("joins two squares that share an edge into a rectangle") func edge() throws {
            let joined = try #require(PieceCutter.union([square, rect(10, 0, 10, 10)]))
            #expect(joined.count == 1)
            #expect(joined[0].count == 4)
            #expect(abs(Geometry.area(joined[0]) - 200) < 1e-3)
        }

        @Test("refuses pieces that don't touch") func apart() {
            #expect(PieceCutter.union([square, rect(20, 0, 5, 5)]) == nil)
        }
    }

    @Suite("crosses")
    struct Crosses {
        @Test("sees a line passing through") func through() {
            #expect(PieceCutter.crosses(square, from: CGPoint(x: -5, y: 5), to: CGPoint(x: 15, y: 5)))
        }

        @Test("ignores a line that passes by") func by() {
            #expect(!PieceCutter.crosses(square, from: CGPoint(x: -5, y: 15), to: CGPoint(x: 15, y: 15)))
        }
    }

    @Suite("overlap")
    struct Overlap {
        @Test("is false for pieces that only share an edge") func edge() {
            #expect(!PieceCutter.overlap(square, rect(10, 0, 10, 10)))
        }

        @Test("is true for stacked pieces") func stacked() {
            #expect(PieceCutter.overlap(square, rect(5, 5, 10, 10)))
        }
    }
}
