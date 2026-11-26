import CoreGraphics
import Testing
@testable import QuiltKit

@Suite("Shapes and blocks")
struct ShapesTests {
    @Suite("ShapeKind")
    struct Shapes {
        @Test("every shape is a real polygon", arguments: ShapeKind.allCases)
        func polygon(kind: ShapeKind) {
            let pts = kind.points(size: 4, center: CGPoint(x: 10, y: 10))
            #expect(pts.count >= 3)
            #expect(Geometry.area(pts) > 0)
        }

        @Test("every shape is centred where asked", arguments: ShapeKind.allCases)
        func centred(kind: ShapeKind) {
            let b = Geometry.bounds(kind.points(size: 4, center: CGPoint(x: 10, y: 10)))
            #expect(abs(b.midX - 10) < 1e-3 && abs(b.midY - 10) < 1e-3)
        }

        @Test("a square is as big as its size") func squareSize() {
            #expect(Geometry.area(ShapeKind.square.points(size: 4, center: .zero)) == 16)
        }
    }

    @Suite("BlockKind")
    struct Blocks {
        @Test("every block covers its square exactly", arguments: BlockKind.allCases)
        func covers(kind: BlockKind) {
            let pieces = kind.pieces(origin: CGPoint(x: 2, y: 2), size: 12)
            let total = pieces.reduce(0) { $0 + $1.area }
            #expect(abs(total - 144) < 1e-3)
            let b = Geometry.bounds(pieces.flatMap(\.points))
            #expect(b == CGRect(x: 2, y: 2, width: 12, height: 12))
        }

        @Test("a nine patch has nine pieces in two fabrics") func ninePatch() {
            let pieces = BlockKind.ninePatch.pieces(origin: .zero, size: 9)
            #expect(pieces.count == 9)
            #expect(Set(pieces.map(\.fabric)).count == 2)
        }
    }
}
