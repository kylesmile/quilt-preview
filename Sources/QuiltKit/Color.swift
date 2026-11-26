import CoreGraphics
import Foundation

/// An sRGB color with components in 0...1.
public struct RGBA: Codable, Hashable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public init(hex: UInt32, alpha: Double = 1) {
        self.init(
            Double((hex >> 16) & 0xFF) / 255,
            Double((hex >> 8) & 0xFF) / 255,
            Double(hex & 0xFF) / 255,
            alpha
        )
    }

    public init(cgColor: CGColor) {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let color = cgColor.converted(to: srgb, intent: .defaultIntent, options: nil) ?? cgColor
        let c = color.components ?? []
        switch c.count {
        case 4...: self.init(Double(c[0]), Double(c[1]), Double(c[2]), Double(c[3]))
        case 2: self.init(Double(c[0]), Double(c[0]), Double(c[0]), Double(c[1]))
        default: self.init(0, 0, 0, 1)
        }
    }

    public var cgColor: CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    public func withAlpha(_ alpha: Double) -> RGBA {
        RGBA(r, g, b, alpha)
    }

    public func mixed(with other: RGBA, amount t: Double) -> RGBA {
        RGBA(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t, a + (other.a - a) * t)
    }

    public var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    public static let white = RGBA(1, 1, 1)
    public static let black = RGBA(0, 0, 0)
}
