import CoreGraphics
@testable import QuiltKit

/// Builds a crisp test picture in a y-down context.
func makeImage(width: Int, height: Int, draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setShouldAntialias(false)
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    draw(ctx)
    return ctx.makeImage()!
}

func fill(_ ctx: CGContext, _ color: RGBA, _ rect: CGRect) {
    ctx.setFillColor(color.cgColor)
    ctx.fill(rect)
}

func colorDistance(_ a: RGBA, _ b: RGBA) -> Double {
    abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b)
}

/// Reads one pixel (top-left origin) from an image.
func pixel(_ image: CGImage, x: Int, y: Int) -> RGBA {
    var bytes = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(
        data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
    return RGBA(Double(bytes[0]) / 255, Double(bytes[1]) / 255, Double(bytes[2]) / 255, Double(bytes[3]) / 255)
}

let square = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 0, y: 10)]

/// Share of pixels darker than mid-grey.
func darkShare(_ image: CGImage) -> Double {
    let w = image.width, h = image.height
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(
        data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    var dark = 0
    for i in 0..<(w * h) where Int(bytes[i * 4]) + Int(bytes[i * 4 + 1]) + Int(bytes[i * 4 + 2]) < 384 { dark += 1 }
    return Double(dark) / Double(w * h)
}
