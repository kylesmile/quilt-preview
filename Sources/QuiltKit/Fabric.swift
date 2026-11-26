import Foundation

public enum FabricStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case solid, stripes, dots, gingham, plaid, chevron, crosshatch, floral, image

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .solid: "Solid"
        case .stripes: "Stripes"
        case .dots: "Polka Dots"
        case .gingham: "Gingham"
        case .plaid: "Plaid"
        case .chevron: "Chevron"
        case .crosshatch: "Crosshatch"
        case .floral: "Floral"
        case .image: "Fabric Photo"
        }
    }

    public var usesSecondaryColor: Bool { self != .solid && self != .image }
    public var hasPrint: Bool { self != .solid }
}

/// How a piece is filled: a solid color, a drawn print, or a photo of real fabric.
public struct Fabric: Codable, Hashable, Sendable {
    public var style: FabricStyle
    public var primary: RGBA
    public var secondary: RGBA
    /// Size of one print repeat, in quilt units (inches).
    public var scale: Double
    /// Print rotation in degrees.
    public var angle: Double
    /// Key into `QuiltPattern.images` when `style == .image`.
    public var imageID: String?

    public init(
        style: FabricStyle = .solid,
        primary: RGBA,
        secondary: RGBA = .white,
        scale: Double = 1,
        angle: Double = 0,
        imageID: String? = nil
    ) {
        self.style = style
        self.primary = primary
        self.secondary = secondary
        self.scale = scale
        self.angle = angle
        self.imageID = imageID
    }

    public static func solid(_ color: RGBA) -> Fabric { Fabric(primary: color) }

    public static let standard = Fabric.solid(RGBA(hex: 0xC9D6DF))

    public static let cream = RGBA(hex: 0xF4EBD9)
    public static let navy = RGBA(hex: 0x1F3A5F)
    public static let barnRed = RGBA(hex: 0xA23B32)
    public static let sage = RGBA(hex: 0x9CAF88)
    public static let mustard = RGBA(hex: 0xD9A441)
    public static let blush = RGBA(hex: 0xE8B4B8)
    public static let teal = RGBA(hex: 0x2A7F7E)
    public static let charcoal = RGBA(hex: 0x3D3D3D)

    /// Ready-made fabrics offered in the inspector.
    public static let presets: [Fabric] = [
        .solid(cream), .solid(navy), .solid(barnRed), .solid(sage),
        .solid(mustard), .solid(blush), .solid(teal), .solid(charcoal),
        Fabric(style: .stripes, primary: cream, secondary: navy, scale: 0.75),
        Fabric(style: .dots, primary: blush, secondary: .white, scale: 0.6),
        Fabric(style: .gingham, primary: .white, secondary: barnRed, scale: 0.5),
        Fabric(style: .plaid, primary: sage, secondary: navy, scale: 1.5),
        Fabric(style: .chevron, primary: .white, secondary: teal, scale: 1),
        Fabric(style: .crosshatch, primary: cream, secondary: RGBA(hex: 0x8B6B4A), scale: 0.4, angle: 45),
        Fabric(style: .floral, primary: navy, secondary: blush, scale: 1),
        Fabric(style: .floral, primary: cream, secondary: barnRed, scale: 0.8),
    ]

    /// Fabrics used when adding a ready-made block: background first, then accents.
    public static let blockPalette: [Fabric] = [
        .solid(cream), .solid(navy), .solid(barnRed), .solid(mustard), .solid(sage),
    ]

    /// Solids handed out in turn to new shapes so they stand apart.
    public static let shapeCycle: [Fabric] = [
        .solid(navy), .solid(barnRed), .solid(sage), .solid(mustard), .solid(blush), .solid(teal),
    ]
}
