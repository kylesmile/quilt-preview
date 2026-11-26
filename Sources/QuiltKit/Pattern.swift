import CoreGraphics
import Foundation

/// One cut piece of fabric: a closed polygon in quilt units (inches), y pointing down.
public struct Piece: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var points: [CGPoint]
    public var fabric: Fabric

    public init(id: UUID = UUID(), points: [CGPoint], fabric: Fabric) {
        self.id = id
        self.points = points
        self.fabric = fabric
    }

    public var bounds: CGRect { Geometry.bounds(points) }
    public var area: Double { Geometry.area(points) }
    public var centroid: CGPoint { Geometry.centroid(points) }
    public var path: CGPath { Geometry.path(points) }
    public func contains(_ p: CGPoint) -> Bool { Geometry.contains(points, p) }
}

/// A whole quilt design. Pieces draw in order, so later pieces sit on top.
public struct QuiltPattern: Codable, Equatable, Sendable {
    public var width: Double
    public var height: Double
    public var background: RGBA
    public var pieces: [Piece]
    public var gridSize: Double
    public var showSeams: Bool
    public var seamColor: RGBA
    /// Seam line width in screen points.
    public var seamWidth: Double
    /// Encoded images (fabric photos and the reference photo), keyed by ID.
    public var images: [String: Data]
    public var referenceImageID: String?
    public var referenceRect: CGRect?

    public init(
        width: Double = 48,
        height: Double = 48,
        background: RGBA = RGBA(hex: 0xFAF7F0),
        pieces: [Piece] = [],
        gridSize: Double = 1,
        showSeams: Bool = true,
        seamColor: RGBA = RGBA(0.25, 0.25, 0.25, 0.6),
        seamWidth: Double = 1,
        images: [String: Data] = [:],
        referenceImageID: String? = nil,
        referenceRect: CGRect? = nil
    ) {
        self.width = width
        self.height = height
        self.background = background
        self.pieces = pieces
        self.gridSize = gridSize
        self.showSeams = showSeams
        self.seamColor = seamColor
        self.seamWidth = seamWidth
        self.images = images
        self.referenceImageID = referenceImageID
        self.referenceRect = referenceRect
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = QuiltPattern()
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? d.width
        height = try c.decodeIfPresent(Double.self, forKey: .height) ?? d.height
        background = try c.decodeIfPresent(RGBA.self, forKey: .background) ?? d.background
        pieces = try c.decodeIfPresent([Piece].self, forKey: .pieces) ?? []
        gridSize = try c.decodeIfPresent(Double.self, forKey: .gridSize) ?? d.gridSize
        showSeams = try c.decodeIfPresent(Bool.self, forKey: .showSeams) ?? d.showSeams
        seamColor = try c.decodeIfPresent(RGBA.self, forKey: .seamColor) ?? d.seamColor
        seamWidth = try c.decodeIfPresent(Double.self, forKey: .seamWidth) ?? d.seamWidth
        images = try c.decodeIfPresent([String: Data].self, forKey: .images) ?? [:]
        referenceImageID = try c.decodeIfPresent(String.self, forKey: .referenceImageID)
        referenceRect = try c.decodeIfPresent(CGRect.self, forKey: .referenceRect)
    }
}

public enum QuiltFile {
    public static func encode(_ pattern: QuiltPattern) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(pattern)
    }

    public static func decode(_ data: Data) throws -> QuiltPattern {
        try JSONDecoder().decode(QuiltPattern.self, from: data)
    }
}
