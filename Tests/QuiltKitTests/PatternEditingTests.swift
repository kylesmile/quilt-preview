import CoreGraphics
import Foundation
import Testing
@testable import QuiltKit

@Suite("Block editing")
struct PatternEditingTests {
    static func pattern(_ pieces: Piece...) -> Block {
        Block(name: "Test", pieces: pieces)
    }

    static let box = Piece(points: square, fabric: .solid(Fabric.navy))
    static let wide = Piece(points: [CGPoint(x: 0, y: 0), CGPoint(x: 20, y: 0), CGPoint(x: 20, y: 10), CGPoint(x: 0, y: 10)], fabric: .solid(Fabric.sage))

    @Suite("rotate")
    struct Rotate {
        @Test("turns a wide piece on its side about its centre") func quarterTurn() {
            var p = pattern(wide)
            p.rotate([wide.id], degrees: 90)
            #expect(p.pieces[0].bounds == CGRect(x: 5, y: -5, width: 10, height: 20))
        }

        @Test("keeps the area") func area() {
            var p = pattern(wide)
            p.rotate([wide.id], degrees: 33)
            #expect(abs(p.pieces[0].area - 200) < 1e-3)
        }
    }

    @Suite("flip")
    struct Flip {
        @Test("mirrors a triangle in place") func mirror() {
            let tri = Piece(points: [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 0, y: 10)], fabric: .standard)
            var p = pattern(tri)
            p.flip([tri.id], horizontally: true)
            #expect(Set(p.pieces[0].points) == [CGPoint(x: 10, y: 0), CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10)])
        }
    }

    @Suite("resize and move")
    struct ResizeAndMove {
        @Test("stretches to an exact width, keeping the top-left corner") func resize() {
            var p = pattern(box)
            p.resize([box.id], width: 4)
            #expect(p.pieces[0].bounds == CGRect(x: 0, y: 0, width: 4, height: 10))
        }

        @Test("moves to an exact position") func move() {
            var p = pattern(box)
            p.move([box.id], x: 3, y: 7)
            #expect(p.pieces[0].bounds.origin == CGPoint(x: 3, y: 7))
        }
    }

    @Suite("duplicate and repeat")
    struct DuplicateAndRepeat {
        @Test("duplicates with new IDs and an offset") func duplicate() {
            var p = pattern(box)
            let ids = p.duplicate([box.id], offset: CGVector(dx: 1, dy: 2))
            #expect(p.pieces.count == 2)
            #expect(!ids.contains(box.id))
            #expect(p.pieces[1].bounds.origin == CGPoint(x: 1, y: 2))
        }

        @Test("repeats across rows and columns edge to edge") func grid() {
            var p = pattern(box)
            let ids = p.repeatPieces([box.id], rows: 2, columns: 3)
            #expect(ids.count == 6)
            #expect(p.bounds(of: ids) == CGRect(x: 0, y: 0, width: 30, height: 20))
        }
    }

    @Suite("corners")
    struct Corners {
        @Test("removes a corner") func remove() {
            var p = pattern(box)
            let removed = p.removeVertex(of: box.id, at: 0)
            #expect(removed)
            #expect(p.pieces[0].points.count == 3)
        }

        @Test("refuses to leave fewer than three corners") func minimum() {
            var p = pattern(box)
            p.removeVertex(of: box.id, at: 0)
            let removed = p.removeVertex(of: box.id, at: 0)
            #expect(!removed)
        }

        @Test("inserts a corner") func insert() {
            var p = pattern(box)
            p.insertVertex(into: box.id, at: 1, point: CGPoint(x: 5, y: -2))
            #expect(p.pieces[0].points[1] == CGPoint(x: 5, y: -2))
        }
    }

    @Suite("stacking")
    struct Stacking {
        @Test("hits the top-most piece") func topPiece() {
            let top = Piece(points: square, fabric: .standard)
            #expect(pattern(box, top).topPiece(at: CGPoint(x: 5, y: 5)) == top.id)
        }

        @Test("brings pieces to the front") func front() {
            let top = Piece(points: square, fabric: .standard)
            var p = pattern(box, top)
            p.bringToFront([box.id])
            #expect(p.pieces.last?.id == box.id)
        }
    }

    @Suite("palette")
    struct Palette {
        @Test("groups pieces cut from the same fabric") func groups() {
            let twin = Piece(points: square, fabric: box.fabric)
            let entries = pattern(box, wide, twin).palette
            #expect(entries.count == 2)
            #expect(entries[0].pieceIDs == [box.id, twin.id])
        }
    }

    @Suite("snapToGrid")
    struct SnapToGrid {
        static let wobbly = Piece(
            points: [CGPoint(x: 0.1, y: -0.2), CGPoint(x: 9.8, y: 0.3), CGPoint(x: 10.2, y: 9.9), CGPoint(x: 0.4, y: 10.1)],
            fabric: .standard
        )

        @Test("moves every corner to the nearest grid point") func corners() {
            var b = pattern(Self.wobbly)
            b.snapToGrid(1)
            #expect(b.pieces[0].points == square)
        }

        @Test("snaps to a fractional grid") func half() {
            var b = pattern(Piece(points: [CGPoint(x: 0.3, y: 0), CGPoint(x: 2.2, y: 0), CGPoint(x: 1.1, y: 1.6)], fabric: .standard))
            b.snapToGrid(0.5)
            #expect(b.pieces[0].points == [CGPoint(x: 0.5, y: 0), CGPoint(x: 2, y: 0), CGPoint(x: 1, y: 1.5)])
        }

        @Test("merges corners that land on the same point") func merge() {
            var b = pattern(Piece(points: [CGPoint(x: 0, y: 0), CGPoint(x: 4, y: 0), CGPoint(x: 4.2, y: 0.1), CGPoint(x: 4, y: 4)], fabric: .standard))
            b.snapToGrid(1)
            #expect(b.pieces[0].points.count == 3)
        }

        @Test("removes pieces that collapse to nothing") func collapse() {
            let sliver = Piece(points: [CGPoint(x: 0, y: 0), CGPoint(x: 0.2, y: 0.1), CGPoint(x: 0.1, y: 0.3)], fabric: .standard)
            var b = pattern(box, sliver)
            let removed = b.snapToGrid(1)
            #expect(removed == [sliver.id])
            #expect(b.pieces.map(\.id) == [box.id])
        }

        @Test("leaves other pieces alone when given a selection") func selection() {
            var b = pattern(Self.wobbly, box)
            var other = box
            other.points = [CGPoint(x: 0.3, y: 0.3)] + box.points.dropFirst()
            b.pieces[1] = other
            b.snapToGrid(1, pieces: [Self.wobbly.id])
            #expect(b.pieces[1].points == other.points)
        }
    }

    @Suite("replace")
    struct Replace {
        @Test("swaps one piece for several in the same place in the stack") func stacking() {
            let top = Piece(points: square, fabric: .standard)
            var b = pattern(box, top)
            let ids = b.replace(box.id, with: [square, square])
            #expect(b.pieces.count == 3)
            #expect(b.pieces.last?.id == top.id)
            #expect(Set(b.pieces.prefix(2).map(\.id)) == ids)
            #expect(b.pieces[0].fabric == box.fabric)
        }
    }

    @Suite("prunedImages")
    struct PrunedImages {
        @Test("drops images nothing uses") func prune() {
            let block = pattern(Piece(points: square, fabric: Fabric(style: .image, primary: .white, imageID: "used")))
            var p = QuiltPattern(blocks: [block])
            p.images = ["used": Data([1]), "stale": Data([2])]
            #expect(Set(p.prunedImages().images.keys) == ["used"])
        }
    }
}
