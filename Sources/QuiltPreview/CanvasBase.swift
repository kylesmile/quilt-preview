import AppKit
import Combine
import QuiltKit

/// Zooming, panning and fitting shared by the block and layout canvases.
///
/// Coordinates: the view is flipped (y down) like the design. A design point p sits at
/// `origin + p * zoom` in the view.
class ZoomableCanvasView: NSView {
    weak var controller: EditorController?
    let renderer = QuiltRenderer()
    var zoom: CGFloat = 8
    var origin = CGPoint(x: 40, y: 40)
    var hasFit = false
    /// Set once the user zooms or pans; until then the canvas keeps the design fitted.
    var userMovedView = false
    private var subscription: AnyCancellable?
    private var panStart: (view: CGPoint, origin: CGPoint)?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    func attach(_ controller: EditorController) {
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        self.controller = controller
        subscription = controller.canvasCommands.sink { [weak self] command in
            self?.handle(command)
        }
    }

    /// The area zoom-to-fit frames, in design coordinates.
    var contentRect: CGRect { .zero }

    func toDesign(_ v: CGPoint) -> CGPoint {
        CGPoint(x: (v.x - origin.x) / zoom, y: (v.y - origin.y) / zoom)
    }

    func toView(_ p: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + p.x * zoom, y: origin.y + p.y * zoom)
    }

    func toView(_ r: CGRect) -> CGRect {
        CGRect(origin: toView(r.origin), size: CGSize(width: r.width * zoom, height: r.height * zoom))
    }

    func location(of event: NSEvent) -> CGPoint {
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

    func fitToWindow() {
        let area = contentRect
        guard bounds.width > 20, bounds.height > 20, area.width > 0, area.height > 0 else { return }
        let pad: CGFloat = 36
        zoom = max(0.5, min((bounds.width - pad * 2) / area.width, (bounds.height - pad * 2) / area.height))
        origin = CGPoint(
            x: (bounds.width - area.width * zoom) / 2 - area.minX * zoom,
            y: (bounds.height - area.height * zoom) / 2 - area.minY * zoom
        )
        hasFit = true
        userMovedView = false
        needsDisplay = true
    }

    func zoom(by factor: CGFloat, around v: CGPoint) {
        userMovedView = true
        let p = toDesign(v)
        zoom = min(400, max(0.5, zoom * factor))
        origin = CGPoint(x: v.x - p.x * zoom, y: v.y - p.y * zoom)
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if !hasFit || !userMovedView { fitToWindow() }
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            window.makeFirstResponder(self)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let v = location(of: event)
        if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.option) {
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.01 : event.scrollingDeltaY * 0.1
            zoom(by: exp(delta), around: v)
            return
        }
        userMovedView = true
        let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 12
        origin.x += event.scrollingDeltaX * scale
        origin.y += event.scrollingDeltaY * scale
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        zoom(by: 1 + event.magnification, around: location(of: event))
    }

    // Right- or middle-drag pans.
    override func rightMouseDown(with event: NSEvent) { panStart = (location(of: event), origin) }
    override func rightMouseDragged(with event: NSEvent) { pan(event) }
    override func rightMouseUp(with event: NSEvent) { panStart = nil }
    override func otherMouseDown(with event: NSEvent) { panStart = (location(of: event), origin) }
    override func otherMouseDragged(with event: NSEvent) { pan(event) }
    override func otherMouseUp(with event: NSEvent) { panStart = nil }

    private func pan(_ event: NSEvent) {
        guard let panStart else { return }
        userMovedView = true
        let v = location(of: event)
        origin = CGPoint(x: panStart.origin.x + v.x - panStart.view.x, y: panStart.origin.y + v.y - panStart.view.y)
        needsDisplay = true
    }

    // MARK: Drawing helpers

    func drawBackdrop() {
        NSColor.underPageBackgroundColor.setFill()
        bounds.fill()
    }

    /// Fills a design rectangle with a soft drop shadow, like a sheet of fabric on a table.
    func drawSheet(_ rect: CGRect, color: RGBA, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 10, color: NSColor.black.withAlphaComponent(0.25).cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.fill(toView(rect))
        ctx.restoreGState()
    }

    /// Grid lines every `step` design units inside `area`, darker every `majorEvery` lines.
    func drawGrid(in area: CGRect, step: Double, majorEvery: Int, in ctx: CGContext) {
        let viewStep = step * zoom
        guard viewStep >= 5 else { return }
        let areaInView = toView(area)
        let visible = areaInView.intersection(bounds)
        guard !visible.isNull else { return }
        ctx.saveGState()
        ctx.clip(to: areaInView)
        let firstX = Int(floor((visible.minX - areaInView.minX) / viewStep))
        let lastX = Int(ceil((visible.maxX - areaInView.minX) / viewStep))
        let firstY = Int(floor((visible.minY - areaInView.minY) / viewStep))
        let lastY = Int(ceil((visible.maxY - areaInView.minY) / viewStep))
        let colors = [NSColor.black.withAlphaComponent(0.08).cgColor, NSColor.black.withAlphaComponent(0.2).cgColor]
        for (isMajor, color) in zip([false, true], colors) {
            for i in firstX...lastX where (i % majorEvery == 0) == isMajor {
                let x = (areaInView.minX + CGFloat(i) * viewStep).rounded() + 0.5
                ctx.move(to: CGPoint(x: x, y: visible.minY))
                ctx.addLine(to: CGPoint(x: x, y: visible.maxY))
            }
            for j in firstY...lastY where (j % majorEvery == 0) == isMajor {
                let y = (areaInView.minY + CGFloat(j) * viewStep).rounded() + 0.5
                ctx.move(to: CGPoint(x: visible.minX, y: y))
                ctx.addLine(to: CGPoint(x: visible.maxX, y: y))
            }
            ctx.setStrokeColor(color)
            ctx.setLineWidth(1)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }
}
