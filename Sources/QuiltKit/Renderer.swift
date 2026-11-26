import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Draws pieces and fabrics with Core Graphics. Expects a context in quilt units with y pointing down.
public final class QuiltRenderer {
    private var cache: [String: CGImage] = [:]

    public init() {}

    public func image(for id: String, in images: [String: Data]) -> CGImage? {
        if let cached = cache[id] { return cached }
        guard let data = images[id], let image = ImageLoader.image(from: data) else { return nil }
        cache[id] = image
        return image
    }

    /// Draws pieces, then their seams if the pattern shows them.
    public func draw(_ pieces: [Piece], of pattern: QuiltPattern, in ctx: CGContext, seamWidth: Double) {
        for piece in pieces {
            draw(piece, images: pattern.images, in: ctx)
        }
        if pattern.showSeams {
            strokeSeams(of: pieces, color: pattern.seamColor, width: seamWidth, in: ctx)
        }
    }

    /// Draws the finished quilt, blocks laid out with sashing and border.
    public func draw(_ pattern: QuiltPattern, in ctx: CGContext, seamWidth: Double) {
        draw(pattern.layoutPieces(), of: pattern, in: ctx, seamWidth: seamWidth)
    }

    public func draw(_ piece: Piece, images: [String: Data], in ctx: CGContext) {
        guard piece.points.count >= 3 else { return }
        let path = piece.path
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        fill(piece.fabric, rect: path.boundingBox, anchor: piece.centroid, images: images, in: ctx)
        ctx.restoreGState()
    }

    public func strokeSeams(of pieces: [Piece], color: RGBA, width: Double, in ctx: CGContext) {
        ctx.saveGState()
        for piece in pieces where piece.points.count >= 3 {
            ctx.addPath(piece.path)
        }
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// Fills `rect` with a fabric. The print is laid out around `anchor`, so it moves with the piece.
    public func fill(_ fabric: Fabric, rect: CGRect, anchor: CGPoint, images: [String: Data], in ctx: CGContext) {
        ctx.setFillColor(fabric.primary.cgColor)
        ctx.fill(rect)
        guard fabric.style != .solid, !rect.isEmpty else { return }

        let s = max(fabric.scale, 0.05)
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY),
        ]
        let reach = corners.map { Geometry.distance($0, anchor) }.max() ?? 0
        ctx.saveGState()
        ctx.translateBy(x: anchor.x, y: anchor.y)
        ctx.rotate(by: fabric.angle * .pi / 180)

        let steps = min(Int(ceil(reach / s)) + 1, 300)
        let lo = -Double(steps) * s
        let hi = Double(steps) * s
        let span = stride(from: lo, through: hi, by: s)
        let sec = fabric.secondary

        switch fabric.style {
        case .solid:
            break
        case .stripes:
            ctx.setFillColor(sec.cgColor)
            for x in span { ctx.addRect(CGRect(x: x, y: lo, width: s * 0.5, height: hi - lo)) }
            ctx.fillPath()
        case .dots:
            let r = s * 0.18
            ctx.setFillColor(sec.cgColor)
            for (j, y) in span.enumerated() {
                let offset = j.isMultiple(of: 2) ? 0 : s / 2
                for x in span { ctx.addEllipse(in: CGRect(x: x + offset - r, y: y - r, width: 2 * r, height: 2 * r)) }
            }
            ctx.fillPath()
        case .gingham:
            bands(width: s * 0.5, color: sec.withAlpha(sec.a * 0.55), lo: lo, hi: hi, step: s, offset: 0, in: ctx)
        case .plaid:
            bands(width: s * 0.4, color: sec.withAlpha(sec.a * 0.5), lo: lo, hi: hi, step: s, offset: 0, in: ctx)
            bands(width: s * 0.06, color: sec.mixed(with: .white, amount: 0.6).withAlpha(0.8), lo: lo, hi: hi, step: s, offset: s * 0.7, in: ctx)
        case .chevron:
            ctx.setStrokeColor(sec.cgColor)
            ctx.setLineWidth(s * 0.18)
            ctx.setLineJoin(.miter)
            for y in stride(from: lo, through: hi, by: s * 0.6) {
                ctx.move(to: CGPoint(x: lo, y: y))
                var up = true
                for x in stride(from: lo + s / 2, through: hi, by: s / 2) {
                    ctx.addLine(to: CGPoint(x: x, y: up ? y - s * 0.3 : y))
                    up.toggle()
                }
            }
            ctx.strokePath()
        case .crosshatch:
            ctx.setStrokeColor(sec.cgColor)
            ctx.setLineWidth(s * 0.12)
            for v in stride(from: lo, through: hi, by: s / 2) {
                ctx.move(to: CGPoint(x: v, y: lo))
                ctx.addLine(to: CGPoint(x: v, y: hi))
                ctx.move(to: CGPoint(x: lo, y: v))
                ctx.addLine(to: CGPoint(x: hi, y: v))
            }
            ctx.strokePath()
        case .floral:
            drawFlowers(span: Array(span), step: s, color: sec, in: ctx)
        case .image:
            if let id = fabric.imageID, let image = image(for: id, in: images) {
                let tw = s * 4
                let th = tw * Double(image.height) / Double(max(image.width, 1))
                let nx = min(Int(ceil(reach / tw)) + 1, 60)
                let ny = min(Int(ceil(reach / th)) + 1, 60)
                for iy in -ny...ny {
                    for ix in -nx...nx {
                        Self.drawImage(image, in: CGRect(x: Double(ix) * tw, y: Double(iy) * th, width: tw, height: th), context: ctx)
                    }
                }
            }
        }
        ctx.restoreGState()
    }

    private func bands(width: Double, color: RGBA, lo: Double, hi: Double, step: Double, offset: Double, in ctx: CGContext) {
        ctx.setFillColor(color.cgColor)
        for v in stride(from: lo, through: hi, by: step) {
            ctx.addRect(CGRect(x: v + offset, y: lo, width: width, height: hi - lo))
        }
        ctx.fillPath()
        for v in stride(from: lo, through: hi, by: step) {
            ctx.addRect(CGRect(x: lo, y: v + offset, width: hi - lo, height: width))
        }
        ctx.fillPath()
    }

    private func drawFlowers(span: [Double], step s: Double, color: RGBA, in ctx: CGContext) {
        let petals = CGMutablePath()
        let middles = CGMutablePath()
        for (j, y) in span.enumerated() {
            for (i, x) in span.enumerated() {
                var h = UInt64(bitPattern: Int64(i &* 73_856_093 ^ j &* 19_349_663))
                h = (h ^ (h >> 33)) &* 0xFF51_AFD7_ED55_8CCD
                h ^= h >> 33
                let jx = (Double(h & 0xFFFF) / 65535 - 0.5) * s * 0.45
                let jy = (Double((h >> 16) & 0xFFFF) / 65535 - 0.5) * s * 0.45
                let turn = Double((h >> 32) & 0xFFFF) / 65535 * 2 * .pi
                let c = CGPoint(x: x + (j.isMultiple(of: 2) ? 0 : s / 2) + jx, y: y + jy)
                for k in 0..<5 {
                    let a = turn + Double(k) * 2 * .pi / 5
                    let t = CGAffineTransform(translationX: c.x + 0.12 * s * cos(a), y: c.y + 0.12 * s * sin(a)).rotated(by: a)
                    petals.addEllipse(in: CGRect(x: -0.09 * s, y: -0.055 * s, width: 0.18 * s, height: 0.11 * s), transform: t)
                }
                middles.addEllipse(in: CGRect(x: c.x - 0.05 * s, y: c.y - 0.05 * s, width: 0.1 * s, height: 0.1 * s))
            }
        }
        ctx.setFillColor(color.cgColor)
        ctx.addPath(petals)
        ctx.fillPath()
        ctx.setFillColor(color.mixed(with: RGBA(1, 0.88, 0.45), amount: 0.7).cgColor)
        ctx.addPath(middles)
        ctx.fillPath()
    }

    /// Draws an image upright in a y-down context.
    public static func drawImage(_ image: CGImage, in rect: CGRect, context ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    /// Renders the whole quilt to a bitmap.
    public func renderImage(_ pattern: QuiltPattern, pixelsPerUnit ppu: Double) -> CGImage? {
        let w = max(1, Int((pattern.width * ppu).rounded()))
        let h = max(1, Int((pattern.height * ppu).rounded()))
        guard let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: ppu, y: -ppu)
        let quilt = CGRect(x: 0, y: 0, width: pattern.width, height: pattern.height)
        ctx.setFillColor(pattern.background.cgColor)
        ctx.fill(quilt)
        ctx.clip(to: quilt)
        draw(pattern, in: ctx, seamWidth: max(1, pattern.seamWidth) * 1.5 / ppu)
        return ctx.makeImage()
    }
}

public enum ImageLoader {
    public static func image(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Loads an image file, applying its orientation and shrinking it to `maxPixelSize`.
    public static func image(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return thumbnail(source, maxPixelSize: maxPixelSize)
    }

    public static func image(from data: Data, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return thumbnail(source, maxPixelSize: maxPixelSize)
    }

    public static func encode(_ image: CGImage, as type: UTType = .jpeg, quality: Double = 0.85) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, type.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    private static func thumbnail(_ source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
