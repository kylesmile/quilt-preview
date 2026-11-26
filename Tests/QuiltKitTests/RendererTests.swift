import CoreGraphics
import Foundation
import Testing
@testable import QuiltKit

@Suite("QuiltRenderer")
struct RendererTests {
    static let red = RGBA(1, 0, 0)

    static func quilt(_ fabric: Fabric) -> QuiltPattern {
        var p = QuiltPattern(width: 20, height: 10, background: .white)
        p.showSeams = false
        p.pieces = [Piece(points: square, fabric: fabric)]
        return p
    }

    @Test("renders at the requested resolution") func size() {
        let image = QuiltRenderer().renderImage(Self.quilt(.solid(Self.red)), pixelsPerUnit: 10)
        #expect(image?.width == 200 && image?.height == 100)
    }

    @Test("puts pieces right side up") func placement() throws {
        let image = try #require(QuiltRenderer().renderImage(Self.quilt(.solid(Self.red)), pixelsPerUnit: 10))
        #expect(colorDistance(pixel(image, x: 50, y: 50), Self.red) < 0.05)
        #expect(colorDistance(pixel(image, x: 150, y: 50), .white) < 0.05)
    }

    @Test("draws every print style without leaving the piece blank", arguments: FabricStyle.allCases.filter { $0 != .solid && $0 != .image })
    func prints(style: FabricStyle) throws {
        let fabric = Fabric(style: style, primary: .white, secondary: .black, scale: 1)
        let image = try #require(QuiltRenderer().renderImage(Self.quilt(fabric), pixelsPerUnit: 20))
        #expect(darkShare(image) > 0.01)
    }
}
