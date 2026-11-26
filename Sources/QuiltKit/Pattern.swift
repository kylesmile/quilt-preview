import CoreGraphics
import Foundation

/// One cut piece of fabric: a closed polygon in inches, y pointing down.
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

/// A quilt block: pieces laid out in a square of the pattern's block size, top-left at 0,0.
/// Pieces draw in order, so later pieces sit on top.
public struct Block: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var pieces: [Piece]
    /// The picture this block was traced from, if any, and where it sits.
    public var referenceImageID: String?
    public var referenceRect: CGRect?

    public init(id: UUID = UUID(), name: String, pieces: [Piece] = [], referenceImageID: String? = nil, referenceRect: CGRect? = nil) {
        self.id = id
        self.name = name
        self.pieces = pieces
        self.referenceImageID = referenceImageID
        self.referenceRect = referenceRect
    }
}

/// A block placed in one square of the quilt, turned and flipped as needed.
public struct BlockPlacement: Codable, Hashable, Sendable {
    public var blockID: UUID
    /// Clockwise quarter turns, 0...3.
    public var quarterTurns: Int
    /// Mirrored left to right before turning.
    public var flipped: Bool

    public init(blockID: UUID, quarterTurns: Int = 0, flipped: Bool = false) {
        self.blockID = blockID
        self.quarterTurns = ((quarterTurns % 4) + 4) % 4
        self.flipped = flipped
    }
}

/// How blocks are tiled into the quilt: a grid of squares, optional sashing strips between
/// blocks, and an optional border.
public struct QuiltLayout: Codable, Equatable, Sendable {
    public var rows: Int
    public var columns: Int
    /// Row by row; `nil` is an empty square.
    public var cells: [BlockPlacement?]
    public var sashingWidth: Double
    public var sashingFabric: Fabric
    public var borderWidth: Double
    public var borderFabric: Fabric

    public init(
        rows: Int = 4,
        columns: Int = 4,
        cells: [BlockPlacement?]? = nil,
        sashingWidth: Double = 0,
        sashingFabric: Fabric = .solid(Fabric.cream),
        borderWidth: Double = 0,
        borderFabric: Fabric = .solid(Fabric.navy)
    ) {
        self.rows = max(1, rows)
        self.columns = max(1, columns)
        self.cells = cells ?? Array(repeating: nil, count: self.rows * self.columns)
        self.sashingWidth = sashingWidth
        self.sashingFabric = sashingFabric
        self.borderWidth = borderWidth
        self.borderFabric = borderFabric
    }

    public var count: Int { rows * columns }

    public func index(row: Int, column: Int) -> Int { row * columns + column }

    public subscript(row: Int, column: Int) -> BlockPlacement? {
        get { cells[index(row: row, column: column)] }
        set { cells[index(row: row, column: column)] = newValue }
    }

    /// Changes the number of squares. New squares continue the existing pattern, so a
    /// checkerboard stays a checkerboard as it grows.
    public mutating func resize(rows newRows: Int, columns newColumns: Int) {
        let r = max(1, newRows)
        let c = max(1, newColumns)
        var next = [BlockPlacement?](repeating: nil, count: r * c)
        for row in 0..<r {
            for column in 0..<c {
                next[row * c + column] = self[row % rows, column % columns]
            }
        }
        rows = r
        columns = c
        cells = next
    }
}

/// A whole quilt design: blocks, and how they are laid out.
public struct QuiltPattern: Codable, Equatable, Sendable {
    /// Side of every block, in inches.
    public var blockSize: Double
    public var blocks: [Block]
    public var layout: QuiltLayout
    public var background: RGBA
    public var gridSize: Double
    public var showSeams: Bool
    public var seamColor: RGBA
    /// Seam line width in screen points.
    public var seamWidth: Double
    /// Encoded images (fabric photos and reference pictures), keyed by ID.
    public var images: [String: Data]

    public init(
        blockSize: Double = 12,
        blocks: [Block]? = nil,
        layout: QuiltLayout? = nil,
        background: RGBA = RGBA(hex: 0xFAF7F0),
        gridSize: Double = 1,
        showSeams: Bool = true,
        seamColor: RGBA = RGBA(0.25, 0.25, 0.25, 0.6),
        seamWidth: Double = 1,
        images: [String: Data] = [:]
    ) {
        let blocks = blocks ?? [Block(name: "Block 1")]
        self.blockSize = blockSize
        self.blocks = blocks
        self.layout = layout ?? QuiltLayout(cells: Array(repeating: blocks.first.map { BlockPlacement(blockID: $0.id) }, count: 16))
        self.background = background
        self.gridSize = gridSize
        self.showSeams = showSeams
        self.seamColor = seamColor
        self.seamWidth = seamWidth
        self.images = images
    }

    // MARK: Size

    public var width: Double {
        2 * layout.borderWidth + Double(layout.columns) * blockSize + Double(layout.columns + 1) * layout.sashingWidth
    }

    public var height: Double {
        2 * layout.borderWidth + Double(layout.rows) * blockSize + Double(layout.rows + 1) * layout.sashingWidth
    }

    public var blockRect: CGRect { CGRect(x: 0, y: 0, width: blockSize, height: blockSize) }

    /// Where one square of the layout sits in the quilt.
    public func cellRect(row: Int, column: Int) -> CGRect {
        let step = blockSize + layout.sashingWidth
        let start = layout.borderWidth + layout.sashingWidth
        return CGRect(x: start + Double(column) * step, y: start + Double(row) * step, width: blockSize, height: blockSize)
    }

    /// The layout square under a point, if any.
    public func cell(at point: CGPoint) -> (row: Int, column: Int)? {
        for row in 0..<layout.rows {
            for column in 0..<layout.columns where cellRect(row: row, column: column).contains(point) {
                return (row, column)
            }
        }
        return nil
    }

    public func block(_ id: UUID) -> Block? { blocks.first { $0.id == id } }

    public func blockIndex(_ id: UUID) -> Int? { blocks.firstIndex { $0.id == id } }

    /// Maps block coordinates into a layout square, applying the placement's flip and turns.
    public func transform(for placement: BlockPlacement, in rect: CGRect) -> CGAffineTransform {
        let half = blockSize / 2
        var t = CGAffineTransform(translationX: -half, y: -half)
        if placement.flipped { t = t.concatenating(CGAffineTransform(scaleX: -1, y: 1)) }
        t = t.concatenating(CGAffineTransform(rotationAngle: Double(placement.quarterTurns) * .pi / 2))
        return t.concatenating(CGAffineTransform(translationX: rect.midX, y: rect.midY))
    }

    /// Every piece of the finished quilt in quilt coordinates: border, sashing, then blocks.
    public func layoutPieces() -> [Piece] {
        var out: [Piece] = []
        let quilt = CGRect(x: 0, y: 0, width: width, height: height)
        if layout.borderWidth > 0 {
            out.append(Piece(points: Self.corners(quilt), fabric: layout.borderFabric))
        }
        if layout.sashingWidth > 0 {
            let inner = quilt.insetBy(dx: layout.borderWidth, dy: layout.borderWidth)
            out.append(Piece(points: Self.corners(inner), fabric: layout.sashingFabric))
        }
        for row in 0..<layout.rows {
            for column in 0..<layout.columns {
                guard let placement = layout[row, column], let block = block(placement.blockID) else { continue }
                let t = transform(for: placement, in: cellRect(row: row, column: column))
                for piece in block.pieces {
                    out.append(Piece(points: piece.points.map { Geometry.tidy($0.applying(t)) }, fabric: piece.fabric))
                }
            }
        }
        return out
    }

    static func corners(_ r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
    }

    // MARK: Coding

    enum CodingKeys: String, CodingKey {
        case blockSize, blocks, layout, background, gridSize, showSeams, seamColor, seamWidth, images
        // Version 1 files held one free-form set of pieces.
        case width, height, pieces, referenceImageID, referenceRect
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = QuiltPattern()
        background = try c.decodeIfPresent(RGBA.self, forKey: .background) ?? d.background
        gridSize = try c.decodeIfPresent(Double.self, forKey: .gridSize) ?? d.gridSize
        showSeams = try c.decodeIfPresent(Bool.self, forKey: .showSeams) ?? d.showSeams
        seamColor = try c.decodeIfPresent(RGBA.self, forKey: .seamColor) ?? d.seamColor
        seamWidth = try c.decodeIfPresent(Double.self, forKey: .seamWidth) ?? d.seamWidth
        images = try c.decodeIfPresent([String: Data].self, forKey: .images) ?? [:]

        if let blocks = try c.decodeIfPresent([Block].self, forKey: .blocks), !blocks.isEmpty {
            self.blocks = blocks
            blockSize = try c.decodeIfPresent(Double.self, forKey: .blockSize) ?? d.blockSize
            layout = try c.decodeIfPresent(QuiltLayout.self, forKey: .layout)
                ?? QuiltLayout(cells: Array(repeating: BlockPlacement(blockID: blocks[0].id), count: 16))
        } else if c.contains(.pieces) {
            // Older file: the whole quilt becomes one block in a one-square layout.
            let width = try c.decodeIfPresent(Double.self, forKey: .width) ?? 48
            let height = try c.decodeIfPresent(Double.self, forKey: .height) ?? 48
            let block = Block(
                name: "Block 1",
                pieces: try c.decodeIfPresent([Piece].self, forKey: .pieces) ?? [],
                referenceImageID: try c.decodeIfPresent(String.self, forKey: .referenceImageID),
                referenceRect: try c.decodeIfPresent(CGRect.self, forKey: .referenceRect)
            )
            blocks = [block]
            blockSize = max(width, height)
            layout = QuiltLayout(rows: 1, columns: 1, cells: [BlockPlacement(blockID: block.id)])
        } else {
            blocks = d.blocks
            blockSize = d.blockSize
            layout = d.layout
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(blockSize, forKey: .blockSize)
        try c.encode(blocks, forKey: .blocks)
        try c.encode(layout, forKey: .layout)
        try c.encode(background, forKey: .background)
        try c.encode(gridSize, forKey: .gridSize)
        try c.encode(showSeams, forKey: .showSeams)
        try c.encode(seamColor, forKey: .seamColor)
        try c.encode(seamWidth, forKey: .seamWidth)
        try c.encode(images, forKey: .images)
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
