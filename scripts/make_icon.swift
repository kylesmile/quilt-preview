// Draws the app icon (an Ohio Star block) to a 1024px PNG.
// Usage: swift scripts/make_icon.swift <output.png>
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.translateBy(x: 0, y: CGFloat(size))
ctx.scaleBy(x: 1, y: -1)

func color(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

let inset: CGFloat = 100
let block = CGRect(x: inset, y: inset, width: CGFloat(size) - 2 * inset, height: CGFloat(size) - 2 * inset)
let outline = CGPath(roundedRect: block, cornerWidth: 180, cornerHeight: 180, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 30, color: CGColor(gray: 0, alpha: 0.35))
ctx.addPath(outline)
ctx.setFillColor(color(0xF4EBD9))
ctx.fillPath()
ctx.restoreGState()
ctx.addPath(outline)
ctx.clip()

let t = block.width / 3
func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: block.minX + x * t, y: block.minY + y * t) }
func turn(_ q: CGPoint, _ k: Int) -> CGPoint {
    var x = (q.x - block.minX) / t, y = (q.y - block.minY) / t
    for _ in 0..<k { (x, y) = (3 - y, x) }
    return p(x, y)
}
ctx.setFillColor(color(0x1F3A5F))
for k in 0..<4 {
    let m = p(1.5, 0.5)
    ctx.addLines(between: [p(2, 0), p(2, 1), m].map { turn($0, k) }); ctx.closePath()
    ctx.addLines(between: [p(1, 1), p(1, 0), m].map { turn($0, k) }); ctx.closePath()
}
ctx.fillPath()
ctx.setFillColor(color(0xA23B32))
ctx.fill(CGRect(x: block.minX + t, y: block.minY + t, width: t, height: t))

ctx.resetClip()
ctx.addPath(outline)
ctx.setStrokeColor(color(0x8B6B4A))
ctx.setLineWidth(14)
ctx.setLineDash(phase: 0, lengths: [36, 22])
ctx.addPath(CGPath(roundedRect: block.insetBy(dx: 34, dy: 34), cornerWidth: 150, cornerHeight: 150, transform: nil))
ctx.strokePath()

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
