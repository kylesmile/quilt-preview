import CoreGraphics
import Foundation
import Testing
@testable import QuiltKit

@Suite("QuiltFile")
struct QuiltFileTests {
    @Test("round-trips a pattern") func roundTrip() throws {
        var p = QuiltPattern(width: 60, height: 72)
        p.pieces = BlockKind.ohioStar.pieces(origin: .zero, size: 12)
        p.images = ["photo": Data([1, 2, 3])]
        p.referenceImageID = "photo"
        p.referenceRect = CGRect(x: 0, y: 0, width: 60, height: 72)
        #expect(try QuiltFile.decode(QuiltFile.encode(p)) == p)
    }

    @Test("fills in defaults for missing fields") func defaults() throws {
        let p = try QuiltFile.decode(Data(#"{"width": 30}"#.utf8))
        #expect(p.width == 30)
        #expect(p.height == QuiltPattern().height)
        #expect(p.pieces.isEmpty)
    }
}
