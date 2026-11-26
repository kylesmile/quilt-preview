import CoreGraphics
import Testing
@testable import QuiltKit

@Suite("PieceExtractor")
struct PieceExtractorTests {
    static let red = RGBA(0.8, 0.1, 0.1)
    static let green = RGBA(0.1, 0.6, 0.2)
    static let blue = RGBA(0.1, 0.2, 0.8)
    static let yellow = RGBA(0.95, 0.85, 0.2)
    static let cream = RGBA(0.96, 0.92, 0.85)
    static let navy = RGBA(0.12, 0.23, 0.37)

    static let quadrants = makeImage(width: 100, height: 100) { ctx in
        fill(ctx, red, CGRect(x: 0, y: 0, width: 50, height: 50))
        fill(ctx, green, CGRect(x: 50, y: 0, width: 50, height: 50))
        fill(ctx, blue, CGRect(x: 0, y: 50, width: 50, height: 50))
        fill(ctx, yellow, CGRect(x: 50, y: 50, width: 50, height: 50))
    }

    static func options(_ kind: PictureKind, colors: Int?, width: Double = 100) -> ExtractionOptions {
        var o = ExtractionOptions()
        o.kind = kind
        o.colorCount = colors
        o.quiltWidth = width
        return o
    }

    @Suite("with a crisp screenshot of four squares")
    struct CrispQuadrants {
        let result = PieceExtractor.extract(from: quadrants, options: options(.screenshot, colors: 4))

        @Test("finds one piece per square") func count() {
            #expect(result.pieces.count == 4)
        }

        @Test("gives each piece four corners") func corners() {
            #expect(result.pieces.allSatisfy { $0.points.count == 4 })
        }

        @Test("gives each piece a quarter of the area") func areas() {
            #expect(result.pieces.allSatisfy { abs($0.area - 2500) < 10 })
        }

        @Test("colors each piece like the picture") func colors() {
            let topLeft = result.pieces.first { $0.contains(CGPoint(x: 25, y: 25)) }
            #expect(topLeft.map { colorDistance($0.fabric.primary, red) < 0.05 } == true)
            let bottomRight = result.pieces.first { $0.contains(CGPoint(x: 75, y: 75)) }
            #expect(bottomRight.map { colorDistance($0.fabric.primary, yellow) < 0.05 } == true)
        }
    }

    @Suite("with a photo of four squares")
    struct PhotoQuadrants {
        let result = PieceExtractor.extract(from: quadrants, options: options(.photo, colors: 4))

        @Test("still finds four pieces despite smoothing") func count() {
            #expect(result.pieces.count == 4)
        }

        @Test("keeps each piece close to a quarter of the area") func areas() {
            #expect(result.pieces.allSatisfy { abs($0.area - 2500) < 150 })
        }
    }

    @Suite("with an outlined drawing")
    struct Outlined {
        static let image = makeImage(width: 120, height: 120) { ctx in
            fill(ctx, .white, CGRect(x: 0, y: 0, width: 120, height: 120))
            for v in [39, 79] {
                fill(ctx, .black, CGRect(x: v, y: 0, width: 2, height: 120))
                fill(ctx, .black, CGRect(x: 0, y: v, width: 120, height: 2))
            }
        }

        @Test("finds the nine cells between the lines") func cells() {
            let result = PieceExtractor.extract(from: Self.image, options: options(.screenshot, colors: 2))
            #expect(result.pieces.count == 9)
        }

        @Test("does not keep the outlines as a piece") func noOutlinePiece() {
            let result = PieceExtractor.extract(from: Self.image, options: options(.screenshot, colors: 2))
            #expect(result.pieces.allSatisfy { $0.fabric.primary.luminance > 0.9 })
        }

        @Test("keeps the outlines when asked") func keepsOutlines() {
            var o = options(.screenshot, colors: 2)
            o.removeOutlines = false
            let result = PieceExtractor.extract(from: Self.image, options: o)
            #expect(result.pieces.contains { $0.fabric.primary.luminance < 0.1 })
        }
    }

    @Suite("with a half-square triangle")
    struct Triangle {
        static let image = makeImage(width: 100, height: 100) { ctx in
            fill(ctx, cream, CGRect(x: 0, y: 0, width: 100, height: 100))
            ctx.setFillColor(navy.cgColor)
            ctx.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)])
            ctx.fillPath()
        }

        @Test("finds two three-cornered pieces") func triangles() {
            let result = PieceExtractor.extract(from: Self.image, options: options(.screenshot, colors: 2))
            #expect(result.pieces.count == 2)
            #expect(result.pieces.allSatisfy { $0.points.count == 3 })
        }
    }

    @Suite("with specks of noise")
    struct Noise {
        static let image = makeImage(width: 100, height: 100) { ctx in
            fill(ctx, cream, CGRect(x: 0, y: 0, width: 100, height: 100))
            for i in 0..<8 {
                fill(ctx, navy, CGRect(x: 10 + i * 10, y: 15 + (i * 37) % 70, width: 2, height: 2))
            }
        }

        @Test("folds the specks into one piece") func onePiece() {
            let result = PieceExtractor.extract(from: Self.image, options: options(.photo, colors: 2))
            #expect(result.pieces.count == 1)
        }
    }

    @Suite("counting fabrics")
    struct CountingFabrics {
        @Test("counts the flat colors in a screenshot") func screenshot() {
            let result = PieceExtractor.extract(from: quadrants, options: options(.screenshot, colors: nil))
            #expect(result.colorCount == 4)
            #expect(result.pieces.count == 4)
        }

        @Test("uses the count it is given") func given() {
            let result = PieceExtractor.extract(from: quadrants, options: options(.screenshot, colors: 2))
            #expect(result.colorCount == 2)
        }
    }

    @Suite("with pinwheel blocks whose background runs together")
    struct Pinwheels {
        static let blades = [navy, red, green]

        /// 3×3 pinwheel blocks, 80px each, on a cream background.
        static let image = makeImage(width: 240, height: 240) { ctx in
            fill(ctx, cream, CGRect(x: 0, y: 0, width: 240, height: 240))
            for by in 0..<3 {
                for bx in 0..<3 {
                    ctx.setFillColor(blades[(bx + by) % 3].cgColor)
                    for k in 0..<4 {
                        var pts = [CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 0.5)]
                        for _ in 0..<k { pts = pts.map { CGPoint(x: 1 - $0.y, y: $0.x) } }
                        ctx.addLines(between: pts.map { CGPoint(x: Double(bx) * 80 + $0.x * 80, y: Double(by) * 80 + $0.y * 80) })
                        ctx.closePath()
                    }
                    ctx.fillPath()
                }
            }
        }

        let result = PieceExtractor.extract(from: image, options: options(.screenshot, colors: nil, width: 36))

        @Test("finds the six by six grid") func grid() {
            #expect(result.grid == PatternGrid(columns: 6, rows: 6))
        }

        @Test("gives every background triangle its own piece") func pieces() {
            #expect(result.pieces.count == 72)
        }

        @Test("keeps every piece a triangle") func triangles() {
            let counts = result.pieces.map(\.points.count)
            #expect(counts.allSatisfy { $0 == 3 }, "corner counts: \(Dictionary(grouping: counts, by: { $0 }).mapValues(\.count))")
        }

        @Test("separates background triangles that touch only at a point, even without the grid") func noSplit() {
            var o = options(.screenshot, colors: nil, width: 36)
            o.gridSplitting = .off
            #expect(PieceExtractor.extract(from: Self.image, options: o).pieces.count == 72)
        }
    }

    @Suite("with a background shared by neighbouring squares")
    struct SharedBackground {
        /// Two navy squares in opposite corners of a 3×3 grid; the cream fills the rest as one area.
        static let image = makeImage(width: 120, height: 120) { ctx in
            fill(ctx, cream, CGRect(x: 0, y: 0, width: 120, height: 120))
            fill(ctx, navy, CGRect(x: 0, y: 0, width: 40, height: 40))
            fill(ctx, navy, CGRect(x: 80, y: 80, width: 40, height: 40))
        }

        static func split(_ mode: GridSplitting) -> Int {
            var o = options(.screenshot, colors: nil, width: 36)
            o.gridSplitting = mode
            return PieceExtractor.extract(from: image, options: o).pieces.count
        }

        @Test("leaves the background whole when splitting is off") func off() {
            #expect(Self.split(.off) == 3)
        }

        @Test("cuts the wrapped-around background into squares") func merged() {
            #expect(Self.split(.mergedAreas) == 9)
        }

        @Test("cuts every square when asked") func every() {
            #expect(Self.split(.everySquare) == 9)
        }
    }

    @Suite("with a small screenshot of a block drawn with seam lines")
    struct SeamedScreenshot {
        static let paleGreen = RGBA(hex: 0xE9F0CE)
        static let teal = RGBA(hex: 0x05607F)

        /// Like a pattern website's block diagram: 3×3 cells, a teal centre, pale green "house"
        /// shapes pointing out from each side with white triangles beside their tips, white
        /// corner squares, thin grey seams, smooth edges, a little white margin, only 260px wide.
        static let image = drawBlock(tipInset: 0)

        /// `tipInset` sets each house's point that far (in cells) in from the block edge, leaving
        /// a thin white border, like many pattern diagrams.
        static func drawBlock(tipInset: Double) -> CGImage {
            let size = 260, margin = 4.0, cell = 84.0
            let ctx = CGContext(
                data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            ctx.translateBy(x: 0, y: CGFloat(size))
            ctx.scaleBy(x: 1, y: -1)
            ctx.setFillColor(RGBA.white.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: margin + x * cell, y: margin + y * cell) }
            func turn(_ q: CGPoint, _ k: Int) -> CGPoint {
                var x = (q.x - margin) / cell, y = (q.y - margin) / cell
                for _ in 0..<k { (x, y) = (3 - y, x) }
                return p(x, y)
            }
            var shapes: [([CGPoint], RGBA)] = [([p(1, 1), p(2, 1), p(2, 2), p(1, 2)], teal)]
            for k in 0..<4 {
                shapes.append(([p(0, 0), p(1, 0), p(1, 1), p(0, 1)].map { turn($0, k) }, .white))
                let tip = p(1.5, tipInset)
                shapes.append(([p(1, 1), p(1, 0.5), tip, p(2, 0.5), p(2, 1)].map { turn($0, k) }, paleGreen))
                shapes.append(([p(1, 0), p(1.5, 0), tip, p(1, 0.5)].map { turn($0, k) }, .white))
                shapes.append(([p(1.5, 0), p(2, 0), p(2, 0.5), tip].map { turn($0, k) }, .white))
            }
            for (points, color) in shapes {
                ctx.setFillColor(color.cgColor)
                ctx.addLines(between: points)
                ctx.closePath()
                ctx.fillPath()
            }
            ctx.setStrokeColor(RGBA(hex: 0x9A9A9A).cgColor)
            ctx.setLineWidth(1)
            for (points, _) in shapes {
                ctx.addLines(between: points)
                ctx.closePath()
            }
            ctx.strokePath()
            return ctx.makeImage()!
        }

        static func trace(_ image: CGImage) -> ExtractionResult {
            let cropped = image.cropping(to: PieceExtractor.contentBounds(of: image))!
            return PieceExtractor.extract(from: cropped, options: options(.screenshot, colors: nil, width: 12))
        }

        static let result = trace(image)

        @Test("finds every piece, including white ones that only seams separate") func count() {
            #expect(Self.result.pieces.count == 17)
        }

        @Test("tells the pale green from the white, and ignores the seam grey") func fabrics() {
            #expect(Self.result.colorCount == 3)
            #expect(Self.result.pieces.filter { colorDistance($0.fabric.primary, Self.paleGreen) < 0.1 }.count == 4)
        }

        @Test("gives pieces their true number of corners, give or take a stray one") func corners() {
            // 8 triangles, 5 squares and 4 houses have 24 + 20 + 20 corners.
            let total = Self.result.pieces.reduce(0) { $0 + $1.points.count }
            #expect(total >= 64 && total <= 65)
            #expect(Self.result.pieces.filter { $0.points.count == 3 }.count == 8)
        }

        @Test("lines corners up so the block fills its square and edges are true") func aligned() {
            #expect(Self.result.linedUp)
            let corners = Self.result.pieces.flatMap(\.points)
            #expect(corners.allSatisfy { p in
                abs(p.x / 2 - (p.x / 2).rounded()) < 0.1 && abs(p.y / 2 - (p.y / 2).rounded()) < 0.1
            })
            #expect(Geometry.bounds(corners) == CGRect(x: 0, y: 0, width: 12, height: 12))
        }

        @Test("keeps a thin white border between each point and the block edge") func border() {
            let result = Self.trace(Self.drawBlock(tipInset: 0.06))
            let houses = result.pieces.filter { colorDistance($0.fabric.primary, Self.paleGreen) < 0.1 }
            #expect(houses.count == 4)
            // Each house's point stays clear of the edge it points at.
            for house in houses {
                let b = house.bounds
                #expect(b.minX > 0.1 || b.minY > 0.1 || b.maxX < 11.9 || b.maxY < 11.9)
                #expect(b.minX > 0.1 && b.minY > 0.1 && b.maxX < 11.9 && b.maxY < 11.9)
            }
            #expect(result.pieces.count == 17)
        }
    }

    @Suite("contentBounds")
    struct ContentBounds {
        @Test("trims plain margins around the pattern") func trims() {
            let image = makeImage(width: 200, height: 150) { ctx in
                fill(ctx, .white, CGRect(x: 0, y: 0, width: 200, height: 150))
                fill(ctx, navy, CGRect(x: 40, y: 30, width: 100, height: 80))
            }
            #expect(PieceExtractor.contentBounds(of: image) == CGRect(x: 40, y: 30, width: 100, height: 80))
        }

        @Test("keeps the whole picture when there is no margin") func whole() {
            #expect(PieceExtractor.contentBounds(of: quadrants) == CGRect(x: 0, y: 0, width: 100, height: 100))
        }
    }

    @Suite("sizing")
    struct Sizing {
        @Test("scales the result to the quilt width, keeping the shape") func size() {
            let wide = makeImage(width: 200, height: 100) { fill($0, cream, CGRect(x: 0, y: 0, width: 200, height: 100)) }
            let result = PieceExtractor.extract(from: wide, options: options(.screenshot, colors: 1, width: 60))
            #expect(result.size == CGSize(width: 60, height: 30))
            #expect(result.pieces.first?.bounds == CGRect(x: 0, y: 0, width: 60, height: 30))
        }
    }
}
