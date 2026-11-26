import CoreGraphics
import Foundation
import Testing
@testable import QuiltKit

@Suite("QuiltFile")
struct QuiltFileTests {
    @Test("round-trips a pattern") func roundTrip() throws {
        let star = Block(
            name: "Star", pieces: BlockKind.ohioStar.pieces(origin: .zero, size: 12),
            referenceImageID: "photo", referenceRect: CGRect(x: 0, y: 0, width: 12, height: 12)
        )
        var p = QuiltPattern(blocks: [star, Block(name: "Plain")])
        p.checkerboard(p.blocks[0].id, p.blocks[1].id)
        p.layout.sashingWidth = 1.5
        p.images = ["photo": Data([1, 2, 3])]
        #expect(try QuiltFile.decode(QuiltFile.encode(p)) == p)
    }

    @Test("fills in defaults for missing fields") func defaults() throws {
        let p = try QuiltFile.decode(Data(#"{"gridSize": 0.5}"#.utf8))
        #expect(p.gridSize == 0.5)
        #expect(p.blocks.count == 1)
        #expect(p.blockSize == QuiltPattern().blockSize)
    }

    @Suite("with a file from before blocks")
    struct Legacy {
        static let json = #"""
        {"width": 30, "height": 20, "referenceImageID": "ref",
         "pieces": [{"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "points": [[0,0],[30,0],[30,20]],
                     "fabric": {"style": "solid", "primary": {"r":1,"g":0,"b":0,"a":1},
                                "secondary": {"r":1,"g":1,"b":1,"a":1}, "scale": 1, "angle": 0}}]}
        """#

        @Test("turns the old quilt into one block") func oneBlock() throws {
            let p = try QuiltFile.decode(Data(Self.json.utf8))
            #expect(p.blocks.count == 1)
            #expect(p.blocks[0].pieces.count == 1)
            #expect(p.blocks[0].referenceImageID == "ref")
        }

        @Test("lays that block out once at its old size") func layout() throws {
            let p = try QuiltFile.decode(Data(Self.json.utf8))
            #expect(p.blockSize == 30)
            #expect(p.layout.count == 1)
            #expect(p.layout.cells[0]?.blockID == p.blocks[0].id)
        }
    }
}
