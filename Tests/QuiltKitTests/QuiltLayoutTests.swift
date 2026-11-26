import CoreGraphics
import Foundation
import Testing
@testable import QuiltKit

@Suite("Quilt layout")
struct QuiltLayoutTests {
    static let half = Block(name: "Half", pieces: [
        Piece(points: [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 0, y: 10)], fabric: .solid(Fabric.navy)),
    ])

    static func quilt(rows: Int = 2, columns: Int = 3) -> QuiltPattern {
        QuiltPattern(
            blockSize: 10, blocks: [half, Block(name: "Plain")],
            layout: QuiltLayout(rows: rows, columns: columns, cells: Array(repeating: BlockPlacement(blockID: half.id), count: rows * columns))
        )
    }

    @Suite("size")
    struct Size {
        @Test("is the blocks side by side") func plain() {
            let p = quilt()
            #expect(p.width == 30 && p.height == 20)
        }

        @Test("adds sashing between and around blocks, and the border outside") func trimmed() {
            var p = quilt()
            p.layout.sashingWidth = 1
            p.layout.borderWidth = 3
            #expect(p.width == 6 + 30 + 4)
            #expect(p.cellRect(row: 1, column: 1) == CGRect(x: 15, y: 15, width: 10, height: 10))
        }
    }

    @Suite("layoutPieces")
    struct LayoutPieces {
        @Test("places a copy of the block in every square") func copies() {
            #expect(quilt().layoutPieces().count == 6)
        }

        @Test("turns a placed block clockwise") func turned() {
            var p = quilt(rows: 1, columns: 1)
            p.turn([0], quarterTurns: 1)
            let points = Set(p.layoutPieces()[0].points)
            #expect(points == [CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 0, y: 0)])
        }

        @Test("mirrors a flipped block") func flipped() {
            var p = quilt(rows: 1, columns: 1)
            p.flip([0])
            let points = Set(p.layoutPieces()[0].points)
            #expect(points == [CGPoint(x: 10, y: 0), CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10)])
        }

        @Test("puts the border and sashing underneath the blocks") func trims() {
            var p = quilt(rows: 1, columns: 1)
            p.layout.sashingWidth = 1
            p.layout.borderWidth = 2
            let pieces = p.layoutPieces()
            #expect(pieces.count == 3)
            #expect(pieces[0].fabric == p.layout.borderFabric)
            #expect(pieces[1].fabric == p.layout.sashingFabric)
        }
    }

    @Suite("resize")
    struct Resize {
        @Test("continues a checkerboard as it grows") func grows() {
            var p = quilt(rows: 2, columns: 2)
            p.checkerboard(p.blocks[0].id, p.blocks[1].id)
            p.layout.resize(rows: 3, columns: 5)
            #expect(p.layout[2, 4]?.blockID == p.blocks[0].id)
            #expect(p.layout[2, 3]?.blockID == p.blocks[1].id)
        }
    }

    @Suite("blocks")
    struct Blocks {
        @Test("removing a block empties its squares") func remove() {
            var p = quilt()
            let removed = p.removeBlock(half.id)
            #expect(removed)
            #expect(p.layout.cells.allSatisfy { $0 == nil })
        }

        @Test("keeps the last block") func last() {
            var p = QuiltPattern()
            let removed = p.removeBlock(p.blocks[0].id)
            #expect(!removed)
        }

        @Test("duplicates a block with fresh pieces") func duplicate() throws {
            var p = quilt()
            let duplicated = p.duplicateBlock(half.id)
            let copy = try #require(duplicated)
            #expect(p.blocks.count == 3)
            #expect(p.block(copy)?.pieces.first?.id != half.pieces.first?.id)
            #expect(p.block(copy)?.name == "Half Copy")
        }

        @Test("scales pieces when the block size changes") func blockSize() {
            var p = quilt()
            p.setBlockSize(5)
            #expect(p.blocks[0].pieces[0].bounds == CGRect(x: 0, y: 0, width: 5, height: 5))
        }
    }

    @Suite("fabrics")
    struct Fabrics {
        @Test("replaces a fabric everywhere") func replace() {
            var p = quilt()
            p.layout.sashingFabric = .solid(Fabric.navy)
            p.replaceFabric(.solid(Fabric.navy), with: .solid(Fabric.sage))
            #expect(p.blocks[0].pieces[0].fabric == .solid(Fabric.sage))
            #expect(p.layout.sashingFabric == .solid(Fabric.sage))
        }

        @Test("lists the fabrics of the finished quilt") func palette() {
            #expect(quilt().quiltPalette.map(\.pieceIDs.count) == [6])
        }
    }
}
