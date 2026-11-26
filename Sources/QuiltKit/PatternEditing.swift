import CoreGraphics
import Foundation

/// A fabric used in a design, and the pieces cut from it.
public struct PaletteEntry: Identifiable, Hashable, Sendable {
    public var fabric: Fabric
    public var pieceIDs: [UUID]
    public var id: Fabric { fabric }
}

// MARK: - Editing pieces in a block

public extension Block {
    func index(of id: UUID) -> Int? { pieces.firstIndex { $0.id == id } }

    func pieces(in ids: Set<UUID>) -> [Piece] { pieces.filter { ids.contains($0.id) } }

    func bounds(of ids: Set<UUID>) -> CGRect? {
        let points = pieces(in: ids).flatMap(\.points)
        return points.isEmpty ? nil : Geometry.bounds(points)
    }

    /// The top-most piece under a point.
    func topPiece(at point: CGPoint) -> UUID? {
        pieces.last { $0.contains(point) }?.id
    }

    /// Pieces whose centre falls inside a rectangle.
    func pieceIDs(centeredIn rect: CGRect) -> Set<UUID> {
        Set(pieces.filter { rect.contains($0.centroid) }.map(\.id))
    }

    var palette: [PaletteEntry] { Self.palette(of: pieces) }

    static func palette(of pieces: [Piece]) -> [PaletteEntry] {
        var order: [Fabric] = []
        var groups: [Fabric: [UUID]] = [:]
        for piece in pieces {
            if groups[piece.fabric] == nil { order.append(piece.fabric) }
            groups[piece.fabric, default: []].append(piece.id)
        }
        return order.map { PaletteEntry(fabric: $0, pieceIDs: groups[$0] ?? []) }
    }

    mutating func apply(_ transform: CGAffineTransform, to ids: Set<UUID>) {
        for i in pieces.indices where ids.contains(pieces[i].id) {
            pieces[i].points = pieces[i].points.map { Geometry.tidy($0.applying(transform)) }
        }
    }

    mutating func translate(_ ids: Set<UUID>, by offset: CGVector) {
        apply(CGAffineTransform(translationX: offset.dx, y: offset.dy), to: ids)
    }

    /// Turns pieces about the centre of their combined bounds. Positive is clockwise on screen.
    mutating func rotate(_ ids: Set<UUID>, degrees: Double) {
        guard let b = bounds(of: ids) else { return }
        apply(Self.about(CGPoint(x: b.midX, y: b.midY), CGAffineTransform(rotationAngle: degrees * .pi / 180)), to: ids)
    }

    mutating func flip(_ ids: Set<UUID>, horizontally: Bool) {
        guard let b = bounds(of: ids) else { return }
        let t = horizontally ? CGAffineTransform(scaleX: -1, y: 1) : CGAffineTransform(scaleX: 1, y: -1)
        apply(Self.about(CGPoint(x: b.midX, y: b.midY), t), to: ids)
    }

    /// Stretches pieces so their combined bounds take the given size. Keeps the top-left corner.
    mutating func resize(_ ids: Set<UUID>, width: Double? = nil, height: Double? = nil) {
        guard let b = bounds(of: ids) else { return }
        let sx = width.map { b.width > 0 ? max($0, 0.01) / b.width : 1 } ?? 1
        let sy = height.map { b.height > 0 ? max($0, 0.01) / b.height : 1 } ?? 1
        apply(Self.about(b.origin, CGAffineTransform(scaleX: sx, y: sy)), to: ids)
    }

    mutating func scale(_ ids: Set<UUID>, by factor: Double) {
        guard let b = bounds(of: ids) else { return }
        apply(Self.about(CGPoint(x: b.midX, y: b.midY), CGAffineTransform(scaleX: factor, y: factor)), to: ids)
    }

    /// Moves pieces so their combined bounds start at the given corner.
    mutating func move(_ ids: Set<UUID>, x: Double? = nil, y: Double? = nil) {
        guard let b = bounds(of: ids) else { return }
        translate(ids, by: CGVector(dx: (x ?? b.minX) - b.minX, dy: (y ?? b.minY) - b.minY))
    }

    mutating func setVertex(of id: UUID, at index: Int, to point: CGPoint) {
        guard let i = self.index(of: id), pieces[i].points.indices.contains(index) else { return }
        pieces[i].points[index] = point
    }

    mutating func insertVertex(into id: UUID, at index: Int, point: CGPoint) {
        guard let i = self.index(of: id), index >= 0, index <= pieces[i].points.count else { return }
        pieces[i].points.insert(point, at: index)
    }

    /// Removes a corner. Refuses to leave fewer than three.
    @discardableResult
    mutating func removeVertex(of id: UUID, at index: Int) -> Bool {
        guard let i = self.index(of: id), pieces[i].points.count > 3, pieces[i].points.indices.contains(index) else {
            return false
        }
        pieces[i].points.remove(at: index)
        return true
    }

    @discardableResult
    mutating func add(_ newPieces: [Piece]) -> Set<UUID> {
        pieces.append(contentsOf: newPieces)
        return Set(newPieces.map(\.id))
    }

    mutating func remove(_ ids: Set<UUID>) {
        pieces.removeAll { ids.contains($0.id) }
    }

    /// Copies pieces, shifted by `offset`, on top of everything else. Returns the new IDs.
    @discardableResult
    mutating func duplicate(_ ids: Set<UUID>, offset: CGVector) -> Set<UUID> {
        let copies = pieces(in: ids).map { piece in
            Piece(points: piece.points.map { CGPoint(x: $0.x + offset.dx, y: $0.y + offset.dy) }, fabric: piece.fabric)
        }
        return add(copies)
    }

    /// Repeats pieces across a grid of rows and columns, butted edge to edge.
    /// Returns the IDs of every piece in the grid, originals included.
    @discardableResult
    mutating func repeatPieces(_ ids: Set<UUID>, rows: Int, columns: Int, gap: Double = 0) -> Set<UUID> {
        guard let b = bounds(of: ids), rows > 0, columns > 0 else { return ids }
        var all = Set(pieces(in: ids).map(\.id))
        for r in 0..<rows {
            for c in 0..<columns where r > 0 || c > 0 {
                let offset = CGVector(dx: Double(c) * (b.width + gap), dy: Double(r) * (b.height + gap))
                all.formUnion(duplicate(ids, offset: offset))
            }
        }
        return all
    }

    mutating func bringToFront(_ ids: Set<UUID>) {
        let moving = pieces.filter { ids.contains($0.id) }
        pieces.removeAll { ids.contains($0.id) }
        pieces.append(contentsOf: moving)
    }

    mutating func sendToBack(_ ids: Set<UUID>) {
        let moving = pieces.filter { ids.contains($0.id) }
        pieces.removeAll { ids.contains($0.id) }
        pieces.insert(contentsOf: moving, at: 0)
    }

    mutating func updateFabric(of ids: Set<UUID>, _ change: (inout Fabric) -> Void) {
        for i in pieces.indices where ids.contains(pieces[i].id) {
            change(&pieces[i].fabric)
        }
    }

    /// Replaces one piece with several, keeping its place in the stacking order.
    /// Returns the new IDs.
    @discardableResult
    mutating func replace(_ id: UUID, with outlines: [[CGPoint]]) -> Set<UUID> {
        guard let i = index(of: id) else { return [] }
        let fabric = pieces[i].fabric
        let replacements = outlines.map { Piece(points: $0, fabric: fabric) }
        pieces.replaceSubrange(i...i, with: replacements)
        return Set(replacements.map(\.id))
    }

    /// Moves every corner of the given pieces (all pieces when `ids` is nil) to the nearest
    /// grid point. Repeated corners are merged, and pieces that collapse to nothing are removed.
    /// Returns the IDs of the pieces that were removed.
    @discardableResult
    mutating func snapToGrid(_ size: Double, pieces ids: Set<UUID>? = nil) -> Set<UUID> {
        guard size > 0 else { return [] }
        var removed = Set<UUID>()
        for i in pieces.indices where ids?.contains(pieces[i].id) ?? true {
            var points: [CGPoint] = []
            for p in pieces[i].points.map({ Geometry.tidy(Geometry.snap($0, toGrid: size)) }) where points.last != p {
                points.append(p)
            }
            while points.count > 1, points.first == points.last { points.removeLast() }
            if points.count < 3 || Geometry.area(points) < 1e-9 {
                removed.insert(pieces[i].id)
            } else {
                pieces[i].points = points
            }
        }
        remove(removed)
        return removed
    }

    /// Scales every piece, for when the block size changes.
    mutating func scaleAll(by factor: Double) {
        apply(CGAffineTransform(scaleX: factor, y: factor), to: Set(pieces.map(\.id)))
        referenceRect = referenceRect.map {
            CGRect(x: $0.minX * factor, y: $0.minY * factor, width: $0.width * factor, height: $0.height * factor)
        }
    }

    private static func about(_ center: CGPoint, _ t: CGAffineTransform) -> CGAffineTransform {
        CGAffineTransform(translationX: -center.x, y: -center.y)
            .concatenating(t)
            .concatenating(CGAffineTransform(translationX: center.x, y: center.y))
    }
}

// MARK: - Editing the whole quilt

public extension QuiltPattern {
    /// Applies a change to one block.
    mutating func updateBlock(_ id: UUID, _ change: (inout Block) -> Void) {
        guard let i = blockIndex(id) else { return }
        change(&blocks[i])
    }

    /// A name like "Block 3" that no block uses yet.
    func unusedBlockName(_ base: String = "Block") -> String {
        let names = Set(blocks.map(\.name))
        var n = blocks.count + 1
        while names.contains("\(base) \(n)") { n += 1 }
        return base == "Block" || names.contains(base) ? "\(base) \(n)" : base
    }

    @discardableResult
    mutating func addBlock(named name: String? = nil, pieces: [Piece] = []) -> UUID {
        let block = Block(name: name ?? unusedBlockName(), pieces: pieces)
        blocks.append(block)
        return block.id
    }

    /// Copies a block, pieces and all, under a new name. Returns the copy's ID.
    @discardableResult
    mutating func duplicateBlock(_ id: UUID) -> UUID? {
        guard let i = blockIndex(id) else { return nil }
        var copy = blocks[i]
        copy.id = UUID()
        copy.name = unusedBlockName(blocks[i].name + " Copy")
        copy.pieces = copy.pieces.map { Piece(points: $0.points, fabric: $0.fabric) }
        blocks.insert(copy, at: i + 1)
        return copy.id
    }

    /// Deletes a block and empties the squares that used it. The last block can't be removed.
    @discardableResult
    mutating func removeBlock(_ id: UUID) -> Bool {
        guard blocks.count > 1, let i = blockIndex(id) else { return false }
        blocks.remove(at: i)
        layout.cells = layout.cells.map { $0?.blockID == id ? nil : $0 }
        return true
    }

    /// How many layout squares show a block.
    func uses(of id: UUID) -> Int { layout.cells.filter { $0?.blockID == id }.count }

    /// Changes the block size, scaling every block's pieces to match.
    mutating func setBlockSize(_ size: Double) {
        guard size > 0, blockSize > 0, size != blockSize else { return }
        let factor = size / blockSize
        for i in blocks.indices { blocks[i].scaleAll(by: factor) }
        blockSize = size
    }

    // MARK: Layout

    mutating func place(_ blockID: UUID?, in cells: Set<Int>) {
        for i in cells where layout.cells.indices.contains(i) {
            if let blockID {
                let old = layout.cells[i]
                layout.cells[i] = BlockPlacement(blockID: blockID, quarterTurns: old?.quarterTurns ?? 0, flipped: old?.flipped ?? false)
            } else {
                layout.cells[i] = nil
            }
        }
    }

    mutating func turn(_ cells: Set<Int>, quarterTurns: Int) {
        for i in cells where layout.cells.indices.contains(i) {
            guard let p = layout.cells[i] else { continue }
            layout.cells[i] = BlockPlacement(blockID: p.blockID, quarterTurns: p.quarterTurns + quarterTurns, flipped: p.flipped)
        }
    }

    mutating func flip(_ cells: Set<Int>) {
        for i in cells where layout.cells.indices.contains(i) {
            guard let p = layout.cells[i] else { continue }
            // Flipping a turned block mirrors the turn too, so it flips on screen left to right.
            layout.cells[i] = BlockPlacement(blockID: p.blockID, quarterTurns: -p.quarterTurns, flipped: !p.flipped)
        }
    }

    mutating func fill(with blockID: UUID) {
        layout.cells = Array(repeating: BlockPlacement(blockID: blockID), count: layout.count)
    }

    /// Alternates two blocks like a checkerboard, starting with `first` in the top-left square.
    mutating func checkerboard(_ first: UUID, _ second: UUID) {
        for row in 0..<layout.rows {
            for column in 0..<layout.columns {
                layout[row, column] = BlockPlacement(blockID: (row + column).isMultiple(of: 2) ? first : second)
            }
        }
    }

    /// Turns every other square a quarter turn, which makes pinwheels and zigzags from simple blocks.
    mutating func turnAlternateSquares() {
        for row in 0..<layout.rows {
            for column in 0..<layout.columns where !(row + column).isMultiple(of: 2) {
                turn([layout.index(row: row, column: column)], quarterTurns: 1)
            }
        }
    }

    /// Turns each square of every 2×2 group a further quarter turn, so four copies meet in the middle.
    mutating func turnInRings() {
        for row in 0..<layout.rows {
            for column in 0..<layout.columns {
                guard let p = layout[row, column] else { continue }
                let turns = [[0, 1], [3, 2]][row % 2][column % 2]
                layout[row, column] = BlockPlacement(blockID: p.blockID, quarterTurns: turns, flipped: p.flipped)
            }
        }
    }

    // MARK: Fabrics

    /// Every fabric in the finished quilt: blocks as placed, sashing and border.
    var quiltPalette: [PaletteEntry] {
        Block.palette(of: layoutPieces())
    }

    /// Swaps one fabric for another everywhere: in every block, the sashing and the border.
    mutating func replaceFabric(_ old: Fabric, with new: Fabric) {
        for b in blocks.indices {
            for p in blocks[b].pieces.indices where blocks[b].pieces[p].fabric == old {
                blocks[b].pieces[p].fabric = new
            }
        }
        if layout.sashingFabric == old { layout.sashingFabric = new }
        if layout.borderFabric == old { layout.borderFabric = new }
    }

    /// A copy without images that nothing points at.
    func prunedImages() -> QuiltPattern {
        var used = Set(blocks.flatMap(\.pieces).compactMap(\.fabric.imageID))
        used.formUnion(blocks.compactMap(\.referenceImageID))
        if let id = layout.sashingFabric.imageID { used.insert(id) }
        if let id = layout.borderFabric.imageID { used.insert(id) }
        var copy = self
        copy.images = images.filter { used.contains($0.key) }
        return copy
    }
}
