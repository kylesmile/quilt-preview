import AppKit
import Combine
import QuiltKit
import SwiftUI

struct QuiltCanvas: NSViewRepresentable {
    @ObservedObject var controller: EditorController

    func makeNSView(context: Context) -> QuiltCanvasView {
        let view = QuiltCanvasView()
        view.attach(controller)
        return view
    }

    func updateNSView(_ view: QuiltCanvasView, context: Context) {
        view.controllerDidChange()
    }
}

/// The editing surface. Draws the quilt and turns mouse and keys into edits.
///
/// Coordinates: the view is flipped (y down) like the quilt. A quilt point p sits at
/// `origin + p * zoom` in the view.
final class QuiltCanvasView: NSView {
    private weak var controller: EditorController?
    private let renderer = QuiltRenderer()
    private var subscription: AnyCancellable?

    private var zoom: CGFloat = 8
    private var origin = CGPoint(x: 40, y: 40)
    private var hasFit = false

    private enum Drag {
        case none
        case move(start: CGPoint, original: [UUID: [CGPoint]], targets: [CGPoint], name: String)
        case vertex(piece: UUID, index: Int, name: String)
        case marquee(start: CGPoint, current: CGPoint, base: Set<UUID>)
        case pan(start: CGPoint, origin: CGPoint)
    }

    private var drag: Drag = .none
    private var draft: [CGPoint] = []
    private var hover: CGPoint?
    private var lastTool: Tool = .select
    private var trackingArea: NSTrackingArea?

    private let handleRadius: CGFloat = 4.5
    private let snapDistance: CGFloat = 8

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    func attach(_ controller: EditorController) {
        self.controller = controller
        subscription = controller.canvasCommands.sink { [weak self] command in
            self?.handle(command)
        }
    }

    func controllerDidChange() {
        guard let controller else { return }
        if controller.tool != lastTool {
            lastTool = controller.tool
            draft = []
            hover = nil
            window?.invalidateCursorRects(for: self)
        }
        needsDisplay = true
    }

    // MARK: View transform

    private func toQuilt(_ v: CGPoint) -> CGPoint {
        CGPoint(x: (v.x - origin.x) / zoom, y: (v.y - origin.y) / zoom)
    }

    private func toView(_ p: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + p.x * zoom, y: origin.y + p.y * zoom)
    }

    private func location(of event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    private func handle(_ command: CanvasCommand) {
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        switch command {
        case .fit: fitToWindow()
        case .zoomIn: zoom(by: 1.25, around: middle)
        case .zoomOut: zoom(by: 0.8, around: middle)
        }
    }

    private func fitToWindow() {
        guard let controller, bounds.width > 20, bounds.height > 20 else { return }
        let p = controller.pattern
        var area = CGRect(x: 0, y: 0, width: max(p.width, 1), height: max(p.height, 1))
        if let b = p.bounds(of: Set(p.pieces.map(\.id))) { area = area.union(b) }
        let pad: CGFloat = 36
        zoom = max(0.5, min((bounds.width - pad * 2) / area.width, (bounds.height - pad * 2) / area.height))
        origin = CGPoint(
            x: (bounds.width - area.width * zoom) / 2 - area.minX * zoom,
            y: (bounds.height - area.height * zoom) / 2 - area.minY * zoom
        )
        hasFit = true
        needsDisplay = true
    }

    private func zoom(by factor: CGFloat, around v: CGPoint) {
        let p = toQuilt(v)
        zoom = min(400, max(0.5, zoom * factor))
        origin = CGPoint(x: v.x - p.x * zoom, y: v.y - p.y * zoom)
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        if !hasFit { fitToWindow() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            window.makeFirstResponder(self)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        if controller?.tool == .draw { addCursorRect(bounds, cursor: .crosshair) }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let controller, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let pattern = controller.pattern
        controller.visibleCenter = toQuilt(CGPoint(x: bounds.midX, y: bounds.midY))

        NSColor.underPageBackgroundColor.setFill()
        bounds.fill()

        let quilt = CGRect(x: 0, y: 0, width: pattern.width, height: pattern.height)
        let quiltInView = CGRect(origin: origin, size: CGSize(width: quilt.width * zoom, height: quilt.height * zoom))

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 10, color: NSColor.black.withAlphaComponent(0.25).cgColor)
        ctx.setFillColor(pattern.background.cgColor)
        ctx.fill(quiltInView)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: zoom, y: zoom)
        renderer.draw(pattern, in: ctx, seamWidth: pattern.seamWidth / zoom)
        if controller.showReference, let id = pattern.referenceImageID, let rect = pattern.referenceRect,
           let image = renderer.image(for: id, in: pattern.images) {
            ctx.setAlpha(controller.referenceOpacity)
            QuiltRenderer.drawImage(image, in: rect, context: ctx)
            ctx.setAlpha(1)
        }
        ctx.restoreGState()

        if controller.showGrid { drawGrid(pattern, quiltInView: quiltInView, in: ctx) }
        drawSelection(controller, in: ctx)
        drawMarquee(in: ctx)
        drawDraft(in: ctx)
    }

    private func drawGrid(_ pattern: QuiltPattern, quiltInView: CGRect, in ctx: CGContext) {
        let step = pattern.gridSize * zoom
        guard step >= 5 else { return }
        ctx.saveGState()
        ctx.clip(to: quiltInView)
        let visible = quiltInView.intersection(bounds)
        guard !visible.isNull else {
            ctx.restoreGState()
            return
        }
        let minor = NSColor.black.withAlphaComponent(0.08).cgColor
        let major = NSColor.black.withAlphaComponent(0.18).cgColor
        let firstX = Int(floor((visible.minX - origin.x) / step))
        let lastX = Int(ceil((visible.maxX - origin.x) / step))
        let firstY = Int(floor((visible.minY - origin.y) / step))
        let lastY = Int(ceil((visible.maxY - origin.y) / step))
        let majorEvery = max(1, Int((12 / pattern.gridSize).rounded()))
        for (isMajor, color) in [(false, minor), (true, major)] {
            for i in firstX...lastX where (i % majorEvery == 0) == isMajor {
                let x = (origin.x + CGFloat(i) * step).rounded() + 0.5
                ctx.move(to: CGPoint(x: x, y: visible.minY))
                ctx.addLine(to: CGPoint(x: x, y: visible.maxY))
            }
            for j in firstY...lastY where (j % majorEvery == 0) == isMajor {
                let y = (origin.y + CGFloat(j) * step).rounded() + 0.5
                ctx.move(to: CGPoint(x: visible.minX, y: y))
                ctx.addLine(to: CGPoint(x: visible.maxX, y: y))
            }
            ctx.setStrokeColor(color)
            ctx.setLineWidth(1)
            ctx.strokePath()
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
        if vertexCount <= 600 {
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
            if draft.count >= 2 {
                ctx.addLine(to: points[0])
            }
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
        if let hover {
            let v = toView(hover)
            ctx.addEllipse(in: CGRect(x: v.x - 3, y: v.y - 3, width: 6, height: 6))
            ctx.setFillColor(accent)
            ctx.fillPath()
        }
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
        guard let controller else { return nil }
        let tolerance = Double(6 / zoom)
        let pieces = controller.selectedPieces.reversed() + controller.pattern.pieces.reversed()
        for piece in pieces {
            let pts = piece.points
            for i in pts.indices {
                let a = pts[i]
                let b = pts[(i + 1) % pts.count]
                let hit = Geometry.distance(from: p, toSegment: a, b)
                if hit.distance <= tolerance {
                    let point = CGPoint(x: a.x + (b.x - a.x) * hit.t, y: a.y + (b.y - a.y) * hit.t)
                    return (piece.id, i, point)
                }
            }
        }
        return nil
    }

    private var snappingDisabled: Bool { NSEvent.modifierFlags.contains(.command) }

    /// Pulls a point onto a nearby corner of another piece, else onto the grid.
    private func snap(_ p: CGPoint, ignoring ignored: Set<UUID>) -> CGPoint {
        guard let controller, !snappingDisabled else { return p }
        let tolerance = Double(snapDistance / zoom)
        var best: CGPoint?
        var bestD = tolerance
        for piece in controller.pattern.pieces where !ignored.contains(piece.id) {
            for v in piece.points {
                let d = Geometry.distance(v, p)
                if d < bestD {
                    bestD = d
                    best = v
                }
            }
        }
        if let best { return best }
        let quiltCorners = [CGPoint.zero, CGPoint(x: controller.pattern.width, y: controller.pattern.height)]
        for c in quiltCorners where Geometry.distance(c, p) < tolerance { return c }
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

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let controller else { return }
        let v = location(of: event)
        let p = toQuilt(v)

        if controller.tool == .draw {
            addDraftPoint(at: p, clickCount: event.clickCount)
            return
        }

        if event.modifierFlags.contains(.control) || NSEvent.pressedMouseButtons == 4 {
            drag = .pan(start: v, origin: origin)
            return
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
            controller.liveUpdate { $0.insertVertex(into: id, at: edge + 1, point: point) }
            drag = .vertex(piece: id, index: edge + 1, name: "Add Corner")
            return
        }

        if let id = controller.pattern.topPiece(at: p) {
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
            var original: [UUID: [CGPoint]] = [:]
            for piece in controller.pattern.pieces(in: moving) { original[piece.id] = piece.points }
            let targets = controller.pattern.pieces.filter { !moving.contains($0.id) }.flatMap(\.points)
            drag = .move(start: p, original: original, targets: targets, name: name)
            return
        }

        let base = event.modifierFlags.contains(.shift) ? controller.selection : []
        controller.selection = base
        drag = .marquee(start: p, current: p, base: base)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let controller else { return }
        let v = location(of: event)
        let p = toQuilt(v)
        switch drag {
        case .none:
            break
        case let .pan(start, startOrigin):
            origin = CGPoint(x: startOrigin.x + v.x - start.x, y: startOrigin.y + v.y - start.y)
            needsDisplay = true
        case let .vertex(id, index, _):
            let target = snap(p, ignoring: [id])
            controller.liveUpdate { $0.setVertex(of: id, at: index, to: target) }
        case let .move(start, original, targets, _):
            let d = snap(offset: CGVector(dx: p.x - start.x, dy: p.y - start.y), original: original, targets: targets)
            controller.liveUpdate { pattern in
                for i in pattern.pieces.indices {
                    if let points = original[pattern.pieces[i].id] {
                        pattern.pieces[i].points = points.map { Geometry.tidy(CGPoint(x: $0.x + d.dx, y: $0.y + d.dy)) }
                    }
                }
            }
        case let .marquee(start, _, base):
            drag = .marquee(start: start, current: p, base: base)
            let rect = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(start.x - p.x), height: abs(start.y - p.y))
            controller.selection = base.union(controller.pattern.pieceIDs(centeredIn: rect))
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        switch drag {
        case let .vertex(_, _, name), let .move(_, _, _, name):
            controller?.endLiveEdit(name)
        default:
            break
        }
        drag = .none
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        drag = .pan(start: location(of: event), origin: origin)
    }

    override func rightMouseDragged(with event: NSEvent) {
        mouseDragged(with: event)
    }

    override func rightMouseUp(with event: NSEvent) {
        drag = .none
    }

    override func otherMouseDown(with event: NSEvent) {
        drag = .pan(start: location(of: event), origin: origin)
    }

    override func otherMouseDragged(with event: NSEvent) {
        mouseDragged(with: event)
    }

    override func otherMouseUp(with event: NSEvent) {
        drag = .none
    }

    override func mouseMoved(with event: NSEvent) {
        guard controller?.tool == .draw else { return }
        hover = snap(toQuilt(location(of: event)), ignoring: [])
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        let v = location(of: event)
        if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.option) {
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.01 : event.scrollingDeltaY * 0.1
            zoom(by: exp(delta), around: v)
            return
        }
        let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 12
        origin.x += event.scrollingDeltaX * scale
        origin.y += event.scrollingDeltaY * scale
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        zoom(by: 1 + event.magnification, around: location(of: event))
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
            if !draft.isEmpty {
                draft = []
                needsDisplay = true
            } else if controller.tool == .draw {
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
            default: super.keyDown(with: event)
            }
        }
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
