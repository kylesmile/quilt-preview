import CoreGraphics
import Testing
@testable import QuiltKit

@Suite("Geometry")
struct GeometryTests {
    @Suite("area and centroid")
    struct AreaAndCentroid {
        @Test("measures a square") func squareArea() {
            #expect(Geometry.area(square) == 100)
        }

        @Test("finds the middle of a square") func squareCentroid() {
            #expect(Geometry.centroid(square) == CGPoint(x: 5, y: 5))
        }

        @Test("gives zero for fewer than three points") func degenerate() {
            #expect(Geometry.area([CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)]) == 0)
        }
    }

    @Suite("contains")
    struct Contains {
        @Test("is true inside") func inside() {
            #expect(Geometry.contains(square, CGPoint(x: 3, y: 7)))
        }

        @Test("is false outside") func outside() {
            #expect(!Geometry.contains(square, CGPoint(x: 11, y: 5)))
        }
    }

    @Suite("simplifyClosed")
    struct SimplifyClosed {
        @Test("drops points that lie on straight edges") func collinear() {
            let busy = [
                CGPoint(x: 0, y: 0), CGPoint(x: 5, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 5),
                CGPoint(x: 10, y: 10), CGPoint(x: 5, y: 10), CGPoint(x: 0, y: 10), CGPoint(x: 0, y: 5),
            ]
            #expect(Set(Geometry.simplifyClosed(busy, tolerance: 0.5)) == Set(square))
        }

        @Test("turns a pixel staircase into a straight diagonal") func staircase() {
            var steps: [CGPoint] = [CGPoint(x: 0, y: 0)]
            for i in 0..<10 {
                steps.append(CGPoint(x: i, y: i + 1))
                steps.append(CGPoint(x: i + 1, y: i + 1))
            }
            steps.append(CGPoint(x: 0, y: 10))
            let simple = Geometry.simplifyClosed(steps, tolerance: 1.5)
            #expect(simple.count == 3)
        }
    }

    @Suite("removeShortEdges")
    struct RemoveShortEdges {
        @Test("folds a tiny jog into the nearby corner") func jog() {
            let jogged = [
                CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 9.5),
                CGPoint(x: 9.6, y: 10), CGPoint(x: 0, y: 10),
            ]
            #expect(Geometry.removeShortEdges(jogged, minLength: 1).count == 4)
        }

        @Test("never drops below three corners") func floor() {
            let tiny = [CGPoint(x: 0, y: 0), CGPoint(x: 0.1, y: 0), CGPoint(x: 0, y: 0.1)]
            #expect(Geometry.removeShortEdges(tiny, minLength: 1).count == 3)
        }
    }

    @Suite("convexHull")
    struct ConvexHull {
        @Test("wraps an L shape in its outer corners") func lShape() {
            let l = [
                CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 4),
                CGPoint(x: 4, y: 4), CGPoint(x: 4, y: 10), CGPoint(x: 0, y: 10),
            ]
            #expect(Geometry.area(Geometry.convexHull(l)) == 82)
        }
    }

    @Suite("snap")
    struct Snap {
        @Test("rounds to the nearest grid line") func grid() {
            #expect(Geometry.snap(CGPoint(x: 1.3, y: 2.6), toGrid: 0.5) == CGPoint(x: 1.5, y: 2.5))
        }
    }
}
