import AppKit
import QuiltKit
import SwiftUI

struct BlockCanvas: NSViewRepresentable {
    @ObservedObject var controller: EditorController

    func makeNSView(context: Context) -> BlockCanvasView {
        let view = BlockCanvasView()
        view.attach(controller)
        return view
    }

    func updateNSView(_ view: BlockCanvasView, context: Context) {
        view.controllerDidChange()
    }
}

/// Edits one block: select, move and reshape pieces, draw new ones, and cut them.
final class BlockCanvasView: ZoomableCanvasView {
    private enum Drag {
        case none
        case move(start: CGPoint, original: [UUID: [CGPoint]], targets: [CGPoint], name: String)
        case vertex(piece: UUID, index: Int, name: String)
        case marquee(start: CGPoint, current: CGPoint, base: Set<UUID>)
        case cut(start: CGPoint, current: CGPoint)
    }

    private var drag: Drag = .none
    private var draft: [CGPoint] = []
    private var hover: CGPoint?
    private var lastTool: Tool = .select
    private var lastBlockID: UUID?
    private var trackingArea: NSTrackingArea?

    private let handleRadius: CGFloat = 4.5
    private let snapDistance: CGFloat = 8

    private var block: Block? { controller?.currentBlock }
    private var blockSize: Double { controller?.pattern.blockSize ?? 12 }

    override var contentRect: CGRect { CGRect(x: 0, y: 0, width: blockSize, height: blockSize) }

    func controllerDidChange() {
        guard let controller else { return }
        if controller.tool != lastTool {
            lastTool = controller.tool
            draft = []
            hover = nil
            drag = .none
            window?.invalidateCursorRects(for: self)
        }
        if controller.currentBlockID != lastBlockID {
            lastBlockID = controller.currentBlockID
            draft = []
            fitToWindow()
        }
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        if controller?.tool != .select { addCursorRect(bounds, cursor: .crosshair) }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let controller, let block, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let pattern = controller.pattern
        controller.visibleCenter = toDesign(CGPoint(x: bounds.midX, y: bounds.midY))
        let s = blockSize
        let blockRect = CGRect(x: 0, y: 0, width: s, height: s)

        drawBackdrop()
        if controller.showNeighbors { drawNeighbors(block, pattern: pattern, in: ctx) }
        drawSheet(blockRect, color: pattern.background, in: ctx)

        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: zoom, y: zoom)
        renderer.draw(block.pieces, of: pattern, in: ctx, seamWidth: pattern.seamWidth / zoom)
        if controller.showReference, let id = block.referenceImageID, let rect = block.referenceRect,
           let image = renderer.image(for: id, in: pattern.images) {
            ctx.setAlpha(controller.referenceOpacity)
            QuiltRenderer.drawImage(image, in: rect, context: ctx)
            ctx.setAlpha(1)
        }
        ctx.restoreGState()

        if controller.showGrid {
            let majorEvery = max(1, Int((s / 4 / pattern.gridSize).rounded()))
            drawGrid(in: blockRect, step: pattern.gridSize, majorEvery: majorEvery, in: ctx)
        }
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(toView(blockRect).insetBy(dx: -0.5, dy: -0.5))

        drawSelection(controller, in: ctx)
        drawMarquee(in: ctx)
        drawDraft(in: ctx)
        drawCutLine(in: ctx)
    }

    /// Faint copies of the block on every side, to show how it repeats in the quilt.
    private func drawNeighbors(_ block: Block, pattern: QuiltPattern, in ctx: CGContext) {
        let s = blockSize
        ctx.saveGState()
        ctx.setAlpha(0.35)
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                let rect = CGRect(x: Double(dx) * s, y: Double(dy) * s, width: s, height: s)
                guard toView(rect).intersects(bounds) else { continue }
                ctx.saveGState()
                ctx.setFillColor(pattern.background.cgColor)
                ctx.fill(toView(rect))
                ctx.translateBy(x: origin.x + rect.minX * zoom, y: origin.y + rect.minY * zoom)
                ctx.scaleBy(x: zoom, y: zoom)
                renderer.draw(block.pieces, of: pattern, in: ctx, seamWidth: pattern.seamWidth / zoom)
                ctx.restoreGState()
            }
        }
        ctx.restoreGState()
    }

    private func drawSelection(_ controller: EditorController, in ctx: CGContext) {
        let pieces = controller.selectedPieces
        guard !pieces.isEmpty else { return }
        let accent = NSColor.controlAccentColor.cgColor
        ctx.saveGState()
        for piece in pieces {
            ctx.addPath(Geometry.path(piece.points.map(toView)))
        }
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(4)
        ctx.setLineJoin(.round)
        ctx.replacePathWithStrokedPath()
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.7).cgColor)
        ctx.fillPath()
        for piece in pieces {
            ctx.addPath(Geometry.path(piece.points.map(toView)))
        }
        ctx.setStrokeColor(accent)
        ctx.setLineWidth(2)
        ctx.strokePath()

        let vertexCount = pieces.reduce(0) { $0 + $1.points.count }
        if vertexCount <= 600, controller.tool == .select {
            let r = handleRadius
            for piece in pieces {
                for p in piece.points {
                    let v = toView(p)
                    ctx.addRect(CGRect(x: v.x - r, y: v.y - r, width: 2 * r, height: 2 * r))
                }
            }
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(1.5)
            ctx.drawPath(using: .fillStroke)
        }
        ctx.restoreGState()
    }

    private func drawMarquee(in ctx: CGContext) {
        guard case let .marquee(start, current, _) = drag else { return }
        let a = toView(start)
        let b = toView(current)
        let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        ctx.setFillColor(NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor)
        ctx.fill(rect)
        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(rect.insetBy(dx: 0.5, dy: 0.5))
    }

    private func drawDraft(in ctx: CGContext) {
        guard controller?.tool == .draw else { return }
        let accent = NSColor.controlAccentColor.cgColor
        var points = draft.map(toView)
        if let hover { points.append(toView(hover)) }
        if points.count >= 2 {
            ctx.addLines(between: points)
            if draft.count >= 2 { ctx.addLine(to: points[0]) }
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(1.5)
            ctx.setLineDash(phase: 0, lengths: [5, 3])
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
        }
        for (i, v) in draft.map(toView).enumerated() {
            let r: CGFloat = i == 0 ? 6 : 4
            ctx.addEllipse(in: CGRect(x: v.x - r, y: v.y - r, width: 2 * r, height: 2 * r))
        }
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.setStrokeColor(accent)
        ctx.setLineWidth(1.5)
        ctx.drawPath(using: .fillStroke)
        drawHoverDot(in: ctx)
    }

    private func drawCutLine(in ctx: CGContext) {
        guard controller?.tool == .cut else { return }
        if case let .cut(start, current) = drag {
            let a = toView(start)
            let b = toView(current)
            // Show the full line the cut follows, faintly, and the drawn part strongly.
            let d = CGPoint(x: b.x - a.x, y: b.y - a.y)
            let length = max(hypot(d.x, d.y), 1)
            let far = 4000 / length
            ctx.move(to: CGPoint(x: a.x - d.x * far, y: a.y - d.y * far))
            ctx.addLine(to: CGPoint(x: b.x + d.x * far, y: b.y + d.y * far))
            ctx.setStrokeColor(NSColor.systemRed.withAlphaComponent(0.35).cgColor)
            ctx.setLineWidth(1)
            ctx.setLineDash(phase: 0, lengths: [6, 4])
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
            ctx.move(to: a)
            ctx.addLine(to: b)
            ctx.setStrokeColor(NSColor.systemRed.cgColor)
            ctx.setLineWidth(2)
            ctx.strokePath()
        }
        drawHoverDot(in: ctx)
    }

    private func drawHoverDot(in ctx: CGContext) {
        guard let hover else { return }
        let v = toView(hover)
        ctx.addEllipse(in: CGRect(x: v.x - 3, y: v.y - 3, width: 6, height: 6))
        ctx.setFillColor(controller?.tool == .cut ? NSColor.systemRed.cgColor : NSColor.controlAccentColor.cgColor)
        ctx.fillPath()
    }

    // MARK: Hit testing and snapping

    private func hitVertex(at v: CGPoint) -> (UUID, Int)? {
        guard let controller else { return nil }
        for piece in controller.selectedPieces.reversed() {
            for (i, p) in piece.points.enumerated() where Geometry.distance(toView(p), v) <= handleRadius + 2 {
                return (piece.id, i)
            }
        }
        return nil
    }

    private func hitEdge(at p: CGPoint) -> (UUID, Int, CGPoint)? {
        guard let controller, let block else { return nil }
        let tolerance = Double(6 / zoom)
        for piece in controller.selectedPieces.reversed() + block.pieces.reversed() {
            let pts = piece.points
            for i in pts.indices {
                let a = pts[i]
                let b = pts[(i + 1) % pts.count]
                let hit = Geometry.distance(from: p, toSegment: a, b)
                if hit.distance <= tolerance {
                    return (piece.id, i, CGPoint(x: a.x + (b.x - a.x) * hit.t, y: a.y + (b.y - a.y) * hit.t))
                }
            }
        }
        return nil
    }

    private var snappingDisabled: Bool { NSEvent.modifierFlags.contains(.command) }

    /// Pulls a point onto a nearby corner of another piece or the block, else onto the grid.
    private func snap(_ p: CGPoint, ignoring ignored: Set<UUID>) -> CGPoint {
        guard let controller, let block, !snappingDisabled else { return p }
        let tolerance = Double(snapDistance / zoom)
        var best: CGPoint?
        var bestD = tolerance
        let s = blockSize
        let corners = [CGPoint.zero, CGPoint(x: s, y: 0), CGPoint(x: s, y: s), CGPoint(x: 0, y: s)]
        for v in block.pieces.filter({ !ignored.contains($0.id) }).flatMap(\.points) + corners {
            let d = Geometry.distance(v, p)
            if d < bestD {
                bestD = d
                best = v
            }
        }
        if let best { return best }
        return controller.snapToGrid ? Geometry.snap(p, toGrid: controller.pattern.gridSize) : p
    }

    /// Adjusts a move so a moving corner lands on a still corner, else so the group lands on the grid.
    private func snap(offset d: CGVector, original: [UUID: [CGPoint]], targets: [CGPoint]) -> CGVector {
        guard let controller, !snappingDisabled else { return d }
        let tolerance = Double(snapDistance / zoom)
        let moving = original.values.flatMap { $0 }
        var best: CGVector?
        var bestD = tolerance
        if moving.count * targets.count <= 400_000 {
            for v in moving {
                let m = CGPoint(x: v.x + d.dx, y: v.y + d.dy)
                for t in targets {
                    let dist = Geometry.distance(m, t)
                    if dist < bestD {
                        bestD = dist
                        best = CGVector(dx: t.x - v.x, dy: t.y - v.y)
                    }
                }
            }
        }
        if let best { return best }
        guard controller.snapToGrid else { return d }
        let b = Geometry.bounds(moving)
        let corner = CGPoint(x: b.minX + d.dx, y: b.minY + d.dy)
        let snapped = Geometry.snap(corner, toGrid: controller.pattern.gridSize)
        return CGVector(dx: d.dx + snapped.x - corner.x, dy: d.dy + snapped.y - corner.y)
    }

    /// With Shift held, keeps a cut line horizontal, vertical or at 45°.
    private func constrained(_ p: CGPoint, from start: CGPoint) -> CGPoint {
        guard NSEvent.modifierFlags.contains(.shift) else { return p }
        let dx = p.x - start.x
        let dy = p.y - start.y
        let angle = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
        let length = hypot(dx, dy)
        return Geometry.tidy(CGPoint(x: start.x + length * cos(angle), y: start.y + length * sin(angle)))
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let controller, let block else { return }
        let v = location(of: event)
        let p = toDesign(v)

        switch controller.tool {
        case .draw:
            addDraftPoint(at: p, clickCount: event.clickCount)
            return
        case .cut:
            let start = snap(p, ignoring: [])
            drag = .cut(start: start, current: start)
            return
        case .select:
            break
        }

        if let (id, index) = hitVertex(at: v) {
            if event.modifierFlags.contains(.option) {
                controller.removeVertex(of: id, at: index)
                return
            }
            controller.beginLiveEdit()
            drag = .vertex(piece: id, index: index, name: "Reshape")
            return
        }

        if event.clickCount == 2, let (id, edge, point) = hitEdge(at: p) {
            controller.selection = [id]
            controller.beginLiveEdit()
            controller.liveUpdateBlock { $0.insertVertex(into: id, at: edge + 1, point: point) }
            drag = .vertex(piece: id, index: edge + 1, name: "Add Corner")
            return
        }

        if let id = block.topPiece(at: p) {
            if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.command) {
                controller.toggleSelection(id)
                drag = .none
                return
            }
            if !controller.selection.contains(id) { controller.selection = [id] }
            controller.beginLiveEdit()
            var name = "Move"
            if event.modifierFlags.contains(.option) {
                controller.liveDuplicateSelection()
                name = "Duplicate"
            }
            let moving = controller.selection
            guard let current = controller.currentBlock else { return }
            var original: [UUID: [CGPoint]] = [:]
            for piece in current.pieces(in: moving) { original[piece.id] = piece.points }
            let s = blockSize
            let targets = current.pieces.filter { !moving.contains($0.id) }.flatMap(\.points)
                + [CGPoint.zero, CGPoint(x: s, y: 0), CGPoint(x: s, y: s), CGPoint(x: 0, y: s)]
            drag = .move(start: p, original: original, targets: targets, name: name)
            return
        }

        let base = event.modifierFlags.contains(.shift) ? controller.selection : []
        controller.selection = base
        drag = .marquee(start: p, current: p, base: base)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let controller else { return }
        let p = toDesign(location(of: event))
        switch drag {
        case .none:
            break
        case let .cut(start, _):
            drag = .cut(start: start, current: constrained(snap(p, ignoring: []), from: start))
            hover = nil
            needsDisplay = true
        case let .vertex(id, index, _):
            let target = snap(p, ignoring: [id])
            controller.liveUpdateBlock { $0.setVertex(of: id, at: index, to: target) }
        case let .move(start, original, targets, _):
            let d = snap(offset: CGVector(dx: p.x - start.x, dy: p.y - start.y), original: original, targets: targets)
            controller.liveUpdateBlock { block in
                for i in block.pieces.indices {
                    if let points = original[block.pieces[i].id] {
                        block.pieces[i].points = points.map { Geometry.tidy(CGPoint(x: $0.x + d.dx, y: $0.y + d.dy)) }
                    }
                }
            }
        case let .marquee(start, _, base):
            drag = .marquee(start: start, current: p, base: base)
            let rect = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(start.x - p.x), height: abs(start.y - p.y))
            controller.selection = base.union(controller.currentBlock?.pieceIDs(centeredIn: rect) ?? [])
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        switch drag {
        case let .vertex(_, _, name), let .move(_, _, _, name):
            controller?.endLiveEdit(name)
        case let .cut(start, end):
            if Geometry.distance(toView(start), toView(end)) > 4 {
                controller?.cut(from: start, to: end)
            }
        default:
            break
        }
        drag = .none
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        guard let tool = controller?.tool, tool != .select else { return }
        hover = snap(toDesign(location(of: event)), ignoring: [])
        needsDisplay = true
    }

    // MARK: Drawing new shapes

    private func addDraftPoint(at p: CGPoint, clickCount: Int) {
        let point = snap(p, ignoring: [])
        if draft.count >= 3, clickCount >= 2 || Geometry.distance(toView(point), toView(draft[0])) < 9 {
            finishDraft()
            return
        }
        if let last = draft.last, Geometry.distance(last, point) < 1e-6 { return }
        draft.append(point)
        needsDisplay = true
    }

    private func finishDraft() {
        defer {
            draft = []
            needsDisplay = true
        }
        guard draft.count >= 3, Geometry.area(draft) > 1e-4 else { return }
        controller?.addPiece(points: draft)
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        guard let controller else { return super.keyDown(with: event) }
        let step = event.modifierFlags.contains(.shift) ? controller.pattern.gridSize : controller.pattern.gridSize / 8
        switch event.keyCode {
        case 51, 117:
            if controller.tool == .draw, !draft.isEmpty {
                draft.removeLast()
                needsDisplay = true
            } else {
                controller.deleteSelection()
            }
        case 53:
            if !draft.isEmpty || isCutting {
                draft = []
                drag = .none
                needsDisplay = true
            } else if controller.tool != .select {
                controller.tool = .select
            } else {
                controller.selection = []
            }
        case 36, 76:
            finishDraft()
        case 123: controller.nudgeSelection(dx: -step, dy: 0)
        case 124: controller.nudgeSelection(dx: step, dy: 0)
        case 125: controller.nudgeSelection(dx: 0, dy: step)
        case 126: controller.nudgeSelection(dx: 0, dy: -step)
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "v": controller.tool = .select
            case "p": controller.tool = .draw
            case "k": controller.tool = .cut
            default: super.keyDown(with: event)
            }
        }
    }

    private var isCutting: Bool {
        if case .cut = drag { return true }
        return false
    }

    // MARK: Edit menu

    @objc func copy(_ sender: Any?) { controller?.copySelection() }

    @objc func cut(_ sender: Any?) {
        controller?.copySelection()
        controller?.deleteSelection(name: "Cut")
    }

    @objc func paste(_ sender: Any?) { controller?.paste() }

    @objc func delete(_ sender: Any?) { controller?.deleteSelection() }

    override func selectAll(_ sender: Any?) { controller?.selectAll() }
}
