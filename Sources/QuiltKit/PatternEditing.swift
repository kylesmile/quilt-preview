import CoreGraphics
import Foundation

/// A fabric used in a pattern, and the pieces cut from it.
public struct PaletteEntry: Identifiable, Hashable, Sendable {
    public var fabric: Fabric
    public var pieceIDs: [UUID]
    public var id: Fabric { fabric }
}

public extension QuiltPattern {
    // MARK: Lookup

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

    var palette: [PaletteEntry] {
        var order: [Fabric] = []
        var groups: [Fabric: [UUID]] = [:]
        for piece in pieces {
            if groups[piece.fabric] == nil { order.append(piece.fabric) }
            groups[piece.fabric, default: []].append(piece.id)
        }
        return order.map { PaletteEntry(fabric: $0, pieceIDs: groups[$0] ?? []) }
    }

    // MARK: Moving and reshaping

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

    // MARK: Adding and removing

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

    // MARK: Whole quilt

    /// Shrinks or grows the quilt to hug its pieces, moving everything to start at 0,0.
    mutating func fitToPieces() {
        let all = Set(pieces.map(\.id))
        guard let b = bounds(of: all), b.width > 0, b.height > 0 else { return }
        translate(all, by: CGVector(dx: -b.minX, dy: -b.minY))
        if let r = referenceRect { referenceRect = r.offsetBy(dx: -b.minX, dy: -b.minY) }
        width = Double(b.width)
        height = Double(b.height)
    }

    /// A copy without images that nothing points at.
    func prunedImages() -> QuiltPattern {
        var used = Set(pieces.compactMap(\.fabric.imageID))
        if let ref = referenceImageID { used.insert(ref) }
        var copy = self
        copy.images = images.filter { used.contains($0.key) }
        return copy
    }

    private static func about(_ center: CGPoint, _ t: CGAffineTransform) -> CGAffineTransform {
        CGAffineTransform(translationX: -center.x, y: -center.y)
            .concatenating(t)
            .concatenating(CGAffineTransform(translationX: center.x, y: center.y))
    }
}
