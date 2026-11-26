import AppKit
import QuiltKit
import SwiftUI

struct LayoutCanvas: NSViewRepresentable {
    @ObservedObject var controller: EditorController

    func makeNSView(context: Context) -> LayoutCanvasView {
        let view = LayoutCanvasView()
        view.attach(controller)
        view.registerForDraggedTypes([.string])
        return view
    }

    func updateNSView(_ view: LayoutCanvasView, context: Context) {
        view.controllerDidChange()
    }
}

/// Shows the finished quilt. Click squares to select them, drag blocks in from the sidebar,
/// double-click a block to edit it.
final class LayoutCanvasView: ZoomableCanvasView {
    static let dragPrefix = "quiltblock:"

    private var dragStart: Int?
    private var dragBase: Set<Int> = []
    private var dropTarget: Int?
    private var lastSize: CGSize = .zero

    override var contentRect: CGRect {
        guard let p = controller?.pattern else { return .zero }
        return CGRect(x: 0, y: 0, width: p.width, height: p.height)
    }

    func controllerDidChange() {
        let size = contentRect.size
        if size != lastSize {
            lastSize = size
            fitToWindow()
        }
        needsDisplay = true
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let controller, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let pattern = controller.pattern
        drawBackdrop()
        drawSheet(contentRect, color: pattern.background, in: ctx)

        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: zoom, y: zoom)
        renderer.draw(pattern, in: ctx, seamWidth: pattern.seamWidth / zoom)
        ctx.restoreGState()

        let accent = NSColor.controlAccentColor
        for row in 0..<pattern.layout.rows {
            for column in 0..<pattern.layout.columns {
                let index = pattern.layout.index(row: row, column: column)
                let rect = toView(pattern.cellRect(row: row, column: column))
                if pattern.layout.cells[index] == nil {
                    ctx.setStrokeColor(NSColor.secondaryLabelColor.withAlphaComponent(0.5).cgColor)
                    ctx.setLineWidth(1)
                    ctx.setLineDash(phase: 0, lengths: [4, 4])
                    ctx.stroke(rect.insetBy(dx: 3, dy: 3))
                    ctx.setLineDash(phase: 0, lengths: [])
                }
                if controller.cellSelection.contains(index) || dropTarget == index {
                    ctx.setFillColor(accent.withAlphaComponent(0.18).cgColor)
                    ctx.fill(rect)
                    ctx.setStrokeColor(accent.cgColor)
                    ctx.setLineWidth(3)
                    ctx.stroke(rect.insetBy(dx: 1.5, dy: 1.5))
                }
            }
        }
    }

    // MARK: Mouse

    private func cellIndex(at v: CGPoint) -> Int? {
        guard let pattern = controller?.pattern, let cell = pattern.cell(at: toDesign(v)) else { return nil }
        return pattern.layout.index(row: cell.row, column: cell.column)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let controller else { return }
        guard let index = cellIndex(at: location(of: event)) else {
            controller.cellSelection = []
            dragStart = nil
            return
        }
        if event.clickCount == 2, let placement = controller.pattern.layout.cells[index] {
            controller.edit(block: placement.blockID)
            return
        }
        if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.command) {
            if controller.cellSelection.contains(index) {
                controller.cellSelection.remove(index)
            } else {
                controller.cellSelection.insert(index)
            }
            dragBase = controller.cellSelection
        } else {
            controller.cellSelection = [index]
            dragBase = []
        }
        dragStart = index
    }

    /// Dragging across squares selects the rectangle of squares between start and pointer.
    override func mouseDragged(with event: NSEvent) {
        guard let controller, let start = dragStart, let index = cellIndex(at: location(of: event)) else { return }
        let columns = controller.pattern.layout.columns
        let r0 = min(start / columns, index / columns), r1 = max(start / columns, index / columns)
        let c0 = min(start % columns, index % columns), c1 = max(start % columns, index % columns)
        var cells = dragBase
        for r in r0...r1 {
            for c in c0...c1 { cells.insert(r * columns + c) }
        }
        controller.cellSelection = cells
    }

    override func mouseUp(with event: NSEvent) {
        dragStart = nil
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        guard let controller else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 51, 117: controller.place(nil)
        case 53: controller.cellSelection = []
        default:
            switch event.charactersIgnoringModifiers {
            case "r": controller.turnCells(1)
            case "R": controller.turnCells(-1)
            case "f", "F": controller.flipCells()
            default: super.keyDown(with: event)
            }
        }
    }

    @objc func delete(_ sender: Any?) { controller?.place(nil) }

    override func selectAll(_ sender: Any?) { controller?.selectAll() }

    @objc func paste(_ sender: Any?) { controller?.paste() }

    // MARK: Dropping blocks from the sidebar

    private func droppedBlock(_ info: NSDraggingInfo) -> UUID? {
        guard let text = info.draggingPasteboard.string(forType: .string), text.hasPrefix(Self.dragPrefix) else { return nil }
        return UUID(uuidString: String(text.dropFirst(Self.dragPrefix.count)))
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard droppedBlock(sender) != nil else { return [] }
        let target = cellIndex(at: convert(sender.draggingLocation, from: nil))
        if target != dropTarget {
            dropTarget = target
            needsDisplay = true
        }
        return target == nil ? [] : .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropTarget = nil
        needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer {
            dropTarget = nil
            needsDisplay = true
        }
        guard let id = droppedBlock(sender), let cell = cellIndex(at: convert(sender.draggingLocation, from: nil)) else {
            return false
        }
        controller?.drop(id, on: cell)
        return true
    }
}
