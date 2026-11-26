import AppKit
import Combine
import QuiltKit
import SwiftUI
import UniformTypeIdentifiers

enum Tool: String {
    case select, draw, cut
}

/// What the window is working on: the whole quilt's layout, or one block.
enum EditorMode: Hashable {
    case layout
    case block(UUID)
}

enum CanvasCommand {
    case fit, zoomIn, zoomOut
}

struct ImportItem: Identifiable {
    let id = UUID()
    let image: CGImage
    let data: Data
    /// The block the pieces go into, or `nil` to make a new block.
    let blockID: UUID?
}

/// Everything one document window needs: the document, what is being edited and selected,
/// view toggles, and every edit, each registered for undo.
@MainActor
final class EditorController: ObservableObject {
    let document: QuiltDocument
    var undoManager: UndoManager?

    @Published var mode: EditorMode {
        didSet {
            guard mode != oldValue else { return }
            selection = []
            cellSelection = []
            if mode == .layout { tool = .select }
        }
    }
    /// Selected pieces in the current block.
    @Published var selection: Set<UUID> = [] {
        didSet { coalesceKey = nil }
    }
    /// Selected squares of the quilt layout, by index.
    @Published var cellSelection: Set<Int> = [] {
        didSet { coalesceKey = nil }
    }
    @Published var tool: Tool = .select
    @Published var showGrid = true
    @Published var snapToGrid = true
    @Published var showNeighbors = true
    @Published var showReference = false
    @Published var referenceOpacity = 0.5
    @Published var showingRepeat = false
    @Published var importItem: ImportItem?

    let canvasCommands = PassthroughSubject<CanvasCommand, Never>()
    /// Middle of the visible block canvas, in block inches. The canvas keeps it current.
    var visibleCenter: CGPoint?

    private var documentObserver: AnyCancellable?
    private var liveSnapshot: QuiltPattern?
    private var coalesceKey: String?
    private var coalesceTime = Date.distantPast
    private var nextShapeFabric = 0

    init(document: QuiltDocument) {
        self.document = document
        let pattern = document.pattern
        mode = pattern.blocks.allSatisfy(\.pieces.isEmpty) ? .block(pattern.blocks[0].id) : .layout
        documentObserver = document.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
            DispatchQueue.main.async { self?.dropStaleState() }
        }
    }

    /// After an undo, the block being edited or some selected squares may be gone.
    private func dropStaleState() {
        if case let .block(id) = mode, pattern.block(id) == nil { mode = .layout }
        let valid = Set(currentBlock?.pieces.map(\.id) ?? [])
        if !selection.isSubset(of: valid) { selection.formIntersection(valid) }
        let cells = Set(pattern.layout.cells.indices)
        if !cellSelection.isSubset(of: cells) { cellSelection.formIntersection(cells) }
    }

    var pattern: QuiltPattern { document.pattern }

    var currentBlockID: UUID? {
        if case let .block(id) = mode, pattern.block(id) != nil { return id }
        return nil
    }

    var currentBlock: Block? { currentBlockID.flatMap { pattern.block($0) } }
    var selectedPieces: [Piece] { currentBlock?.pieces(in: selection) ?? [] }
    var hasSelection: Bool { !selectedPieces.isEmpty }
    var selectionBounds: CGRect? { currentBlock?.bounds(of: selection) }

    // MARK: Undo

    /// Applies an edit as one undo step. Edits sharing a `coalesce` key in quick succession
    /// (slider drags, color wells) fold into one step.
    func modify(_ name: String, coalesce key: String? = nil, _ change: (inout QuiltPattern) -> Void) {
        let old = document.pattern
        var new = old
        change(&new)
        guard new != old else { return }
        document.pattern = new
        let now = Date()
        if let key, key == coalesceKey, now.timeIntervalSince(coalesceTime) < 1.5 {
            coalesceTime = now
            return
        }
        registerUndo(restoring: old, name: name)
        coalesceKey = key
        coalesceTime = now
    }

    /// Applies an edit to the block being edited.
    func modifyBlock(_ name: String, coalesce key: String? = nil, _ change: (inout Block) -> Void) {
        guard let id = currentBlockID else { return }
        modify(name, coalesce: key) { $0.updateBlock(id, change) }
    }

    private func registerUndo(restoring old: QuiltPattern, name: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                let current = target.document.pattern
                target.document.pattern = old
                target.coalesceKey = nil
                target.registerUndo(restoring: current, name: name)
            }
        }
        undoManager.setActionName(name)
    }

    /// Drags change the pattern many times; these record a single undo step at the end.
    func beginLiveEdit() {
        liveSnapshot = document.pattern
        coalesceKey = nil
    }

    func liveUpdateBlock(_ change: (inout Block) -> Void) {
        guard let id = currentBlockID else { return }
        document.pattern.updateBlock(id, change)
    }

    func endLiveEdit(_ name: String) {
        defer { liveSnapshot = nil }
        guard let snapshot = liveSnapshot, snapshot != document.pattern else { return }
        registerUndo(restoring: snapshot, name: name)
    }

    // MARK: Blocks

    func edit(block id: UUID) { mode = .block(id) }

    func newBlock() {
        var id: UUID?
        modify("New Block") { id = $0.addBlock() }
        if let id { mode = .block(id) }
    }

    func duplicateBlock(_ id: UUID) {
        var copy: UUID?
        modify("Duplicate Block") { copy = $0.duplicateBlock(id) }
        if let copy { mode = .block(copy) }
    }

    func deleteBlock(_ id: UUID) {
        guard pattern.blocks.count > 1 else {
            NSSound.beep()
            return
        }
        if currentBlockID == id { mode = .layout }
        modify("Delete Block") { $0.removeBlock(id) }
    }

    func renameBlock(_ id: UUID, to name: String) {
        modify("Rename Block", coalesce: "rename-\(id)") { $0.updateBlock(id) { $0.name = name } }
    }

    func fillQuilt(with id: UUID) {
        modify("Fill Quilt") { $0.fill(with: id) }
    }

    func setBlockSize(_ size: Double) {
        modify("Change Block Size", coalesce: "block-size") { $0.setBlockSize(size) }
    }

    // MARK: Layout

    var selectedPlacements: [BlockPlacement?] {
        cellSelection.sorted().compactMap { pattern.layout.cells.indices.contains($0) ? pattern.layout.cells[$0] : nil }
    }

    func place(_ blockID: UUID?, in cells: Set<Int>? = nil) {
        let target = cells ?? cellSelection
        guard !target.isEmpty else { return }
        modify(blockID == nil ? "Clear Squares" : "Place Block") { $0.place(blockID, in: target) }
    }

    /// Puts a block dragged from the sidebar into a square, or into every selected square
    /// when it lands on one of them.
    func drop(_ blockID: UUID, on cell: Int) {
        let target = cellSelection.contains(cell) ? cellSelection : [cell]
        place(blockID, in: target)
        cellSelection = target
    }

    func turnCells(_ quarterTurns: Int) {
        let cells = cellSelection
        modify("Turn Block") { $0.turn(cells, quarterTurns: quarterTurns) }
    }

    func flipCells() {
        let cells = cellSelection
        modify("Flip Block") { $0.flip(cells) }
    }

    func resizeLayout(rows: Int? = nil, columns: Int? = nil) {
        modify("Change Layout", coalesce: "layout-size") {
            $0.layout.resize(rows: rows ?? $0.layout.rows, columns: columns ?? $0.layout.columns)
        }
        cellSelection = []
    }

    func checkerboard(_ first: UUID, _ second: UUID) {
        modify("Checkerboard") { $0.checkerboard(first, second) }
    }

    func turnAlternateSquares() {
        modify("Turn Every Other Block") { $0.turnAlternateSquares() }
    }

    func turnInRings() {
        modify("Turn Blocks to Meet") { $0.turnInRings() }
    }

    func replaceFabric(_ old: Fabric, with new: Fabric, key: String) {
        modify("Change Fabric", coalesce: key) { $0.replaceFabric(old, with: new) }
    }

    // MARK: Adding pieces

    private var insertionCenter: CGPoint {
        let s = pattern.blockSize
        let block = CGRect(x: 0, y: 0, width: s, height: s)
        if let c = visibleCenter, block.insetBy(dx: -s, dy: -s).contains(c) { return c }
        return CGPoint(x: block.midX, y: block.midY)
    }

    private func gridAligned(_ points: [CGPoint]) -> [CGPoint] {
        let b = Geometry.bounds(points)
        let target = Geometry.snap(b.origin, toGrid: pattern.gridSize)
        return points.map { Geometry.tidy(CGPoint(x: $0.x + target.x - b.minX, y: $0.y + target.y - b.minY)) }
    }

    private func takeShapeFabric() -> Fabric {
        defer { nextShapeFabric += 1 }
        return Fabric.shapeCycle[nextShapeFabric % Fabric.shapeCycle.count]
    }

    func addShape(_ kind: ShapeKind) {
        guard currentBlockID != nil else { return }
        let size = max(pattern.gridSize * 4, pattern.blockSize / 3)
        let points = gridAligned(kind.points(size: size, center: insertionCenter))
        addPiece(points: points, name: "Add \(kind.displayName)")
    }

    func addPiece(points: [CGPoint], name: String = "Draw Shape") {
        let piece = Piece(points: points, fabric: takeShapeFabric())
        modifyBlock(name) { $0.add([piece]) }
        selection = [piece.id]
    }

    /// Adds a traditional block: into the block being edited, or as a new block from the layout.
    func addReadyMade(_ kind: BlockKind) {
        let pieces = kind.pieces(origin: .zero, size: pattern.blockSize)
        if currentBlockID != nil {
            var ids = Set<UUID>()
            modifyBlock("Add \(kind.displayName)") { ids = $0.add(pieces) }
            selection = ids
        } else {
            var id: UUID?
            modify("Add \(kind.displayName)") { id = $0.addBlock(named: $0.unusedBlockName(kind.displayName), pieces: pieces) }
            if let id { mode = .block(id) }
        }
    }

    // MARK: Editing the selection

    func selectAll() {
        if let block = currentBlock {
            selection = Set(block.pieces.map(\.id))
        } else {
            cellSelection = Set(pattern.layout.cells.indices)
        }
    }

    func toggleSelection(_ id: UUID) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    func deleteSelection(name: String = "Delete") {
        if currentBlockID == nil {
            place(nil)
            return
        }
        let ids = selection
        guard !ids.isEmpty else { return }
        modifyBlock(name) { $0.remove(ids) }
        selection = []
    }

    func duplicateSelection() {
        let ids = selection
        guard !ids.isEmpty else { return }
        let g = pattern.gridSize
        var copies = Set<UUID>()
        modifyBlock("Duplicate") { copies = $0.duplicate(ids, offset: CGVector(dx: g, dy: g)) }
        selection = copies
    }

    /// Duplicates in place during an Option-drag. Call between begin/endLiveEdit.
    func liveDuplicateSelection() {
        let ids = selection
        var copies = Set<UUID>()
        liveUpdateBlock { copies = $0.duplicate(ids, offset: .zero) }
        selection = copies
    }

    func rotateSelection(by degrees: Double) {
        let ids = selection
        modifyBlock("Rotate") { $0.rotate(ids, degrees: degrees) }
    }

    func flipSelection(horizontally: Bool) {
        let ids = selection
        modifyBlock(horizontally ? "Flip Horizontally" : "Flip Vertically") { $0.flip(ids, horizontally: horizontally) }
    }

    func resizeSelection(width: Double? = nil, height: Double? = nil) {
        let ids = selection
        modifyBlock("Resize", coalesce: "resize") { $0.resize(ids, width: width, height: height) }
    }

    func scaleSelection(by factor: Double) {
        let ids = selection
        modifyBlock("Resize", coalesce: "scale") { $0.scale(ids, by: factor) }
    }

    func moveSelection(x: Double? = nil, y: Double? = nil) {
        let ids = selection
        modifyBlock("Move", coalesce: "move") { $0.move(ids, x: x, y: y) }
    }

    func nudgeSelection(dx: Double, dy: Double) {
        let ids = selection
        modifyBlock("Nudge", coalesce: "nudge") { $0.translate(ids, by: CGVector(dx: dx, dy: dy)) }
    }

    func bringSelectionToFront() {
        let ids = selection
        modifyBlock("Bring to Front") { $0.bringToFront(ids) }
    }

    func sendSelectionToBack() {
        let ids = selection
        modifyBlock("Send to Back") { $0.sendToBack(ids) }
    }

    func repeatSelection(rows: Int, columns: Int) {
        let ids = selection
        var all = ids
        modifyBlock("Repeat") { all = $0.repeatPieces(ids, rows: rows, columns: columns) }
        selection = all
    }

    /// Moves corners onto the grid: of the selected pieces, or of the whole block when
    /// nothing is selected. Pieces that collapse to nothing are removed.
    func snapCornersToGrid() {
        guard currentBlockID != nil else { return }
        let ids: Set<UUID>? = hasSelection ? selection : nil
        let grid = pattern.gridSize
        var removed = Set<UUID>()
        modifyBlock(ids == nil ? "Snap Block to Grid" : "Snap Pieces to Grid") { removed = $0.snapToGrid(grid, pieces: ids) }
        selection.subtract(removed)
    }

    func removeVertex(of id: UUID, at index: Int) {
        modifyBlock("Remove Corner") { $0.removeVertex(of: id, at: index) }
    }

    func updateSelectedFabric(_ name: String, _ change: (inout Fabric) -> Void) {
        let ids = selection
        modifyBlock(name, coalesce: name) { $0.updateFabric(of: ids, change) }
    }

    func applyFabric(_ fabric: Fabric) {
        let ids = selection
        modifyBlock("Apply Fabric") { $0.updateFabric(of: ids) { $0 = fabric } }
    }

    // MARK: Cutting

    /// Slices pieces along the line through `a` and `b`: the selected pieces if any,
    /// otherwise every piece the drawn line passes through.
    func cut(from a: CGPoint, to b: CGPoint) {
        guard let block = currentBlock else { return }
        let targets = hasSelection
            ? selectedPieces
            : block.pieces.filter { PieceCutter.crosses($0.points, from: a, to: b) }
        var results: [UUID: [[CGPoint]]] = [:]
        for piece in targets {
            let parts = PieceCutter.split(piece.points, along: a, b)
            if parts.count > 1 { results[piece.id] = parts }
        }
        guard !results.isEmpty else {
            NSSound.beep()
            return
        }
        var newIDs = Set<UUID>()
        modifyBlock("Cut") { block in
            for (id, parts) in results { newIDs.formUnion(block.replace(id, with: parts)) }
        }
        selection = newIDs
    }

    /// The top selected piece cuts its shape out of the pieces under it: the other selected
    /// pieces, or, with one piece selected, every piece it overlaps.
    func cutOutSelection() {
        guard let block = currentBlock, let cutter = block.pieces.last(where: { selection.contains($0.id) }) else { return }
        let stackIndex = block.index(of: cutter.id) ?? 0
        let candidates = selection.count > 1
            ? block.pieces.filter { selection.contains($0.id) && $0.id != cutter.id }
            : Array(block.pieces[..<stackIndex])
        let targets = candidates.filter { PieceCutter.overlap(cutter.points, $0.points) }
        guard !targets.isEmpty else {
            showError("The top piece doesn't overlap any piece to cut from. Move it over another piece first.")
            return
        }
        modifyBlock("Cut Out Shape") { block in
            for target in targets {
                block.replace(target.id, with: PieceCutter.subtract(cutter.points, from: target.points))
            }
        }
        selection = [cutter.id]
    }

    /// Joins the selected pieces into one, cut from the bottom piece's fabric.
    func joinSelection() {
        guard let block = currentBlock, selection.count > 1 else { return }
        let pieces = block.pieces.filter { selection.contains($0.id) }
        guard let bottom = pieces.first, let joined = PieceCutter.union(pieces.map(\.points)) else {
            showError("Only pieces that touch along an edge or overlap can be joined.")
            return
        }
        var newIDs = Set<UUID>()
        modifyBlock("Join Pieces") { block in
            let others = Set(pieces.dropFirst().map(\.id))
            block.remove(others)
            newIDs = block.replace(bottom.id, with: joined)
        }
        selection = newIDs
    }

    // MARK: Importing pattern pictures

    func choosePattern() {
        guard let url = openImagePanel(message: "Choose a screenshot or picture of a quilt block") else { return }
        beginImport(from: url)
    }

    func beginImport(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let image = ImageLoader.image(at: url, maxPixelSize: 2400) else {
            showError("That file couldn't be opened as a picture.")
            return
        }
        beginImport(of: image)
    }

    var clipboardHasPicture: Bool {
        NSPasteboard.general.canReadObject(forClasses: [NSImage.self], options: nil)
    }

    /// Imports a screenshot copied to the clipboard (⌃⇧⌘4 copies one).
    func importFromClipboard() {
        guard let picture = NSImage(pasteboard: NSPasteboard.general),
              let tiff = picture.tiffRepresentation,
              let image = ImageLoader.image(from: tiff, maxPixelSize: 2400)
        else {
            showError("There's no picture on the clipboard. Take a screenshot with ⌃⇧⌘4 to copy one.")
            return
        }
        beginImport(of: image)
    }

    private func beginImport(of image: CGImage) {
        guard let data = ImageLoader.encode(image, as: .png) else {
            showError("That picture couldn't be read.")
            return
        }
        importItem = ImportItem(image: image, data: data, blockID: currentBlockID)
    }

    /// Puts traced pieces into the block they were imported for, or into a new block.
    func applyImport(_ result: ExtractionResult, referenceData: Data, into blockID: UUID?, replace: Bool) {
        let refID = UUID().uuidString
        let rect = CGRect(origin: .zero, size: result.size)
        if let blockID, pattern.block(blockID) != nil {
            modify(replace ? "Replace Block with Picture" : "Add Picture Pieces") { p in
                p.images[refID] = referenceData
                p.updateBlock(blockID) { block in
                    if replace { block.pieces = result.pieces } else { block.add(result.pieces) }
                    if replace || block.referenceImageID == nil {
                        block.referenceImageID = refID
                        block.referenceRect = rect
                    }
                }
            }
            mode = .block(blockID)
        } else {
            var id: UUID?
            modify("New Block from Picture") { p in
                p.images[refID] = referenceData
                id = p.addBlock(named: p.unusedBlockName("Traced Block"), pieces: result.pieces)
                if let id { p.updateBlock(id) { $0.referenceImageID = refID; $0.referenceRect = rect } }
            }
            if let id { mode = .block(id) }
        }
        selection = []
        canvasCommands.send(.fit)
    }

    func removeReferencePicture() {
        modifyBlock("Remove Picture") { block in
            block.referenceImageID = nil
            block.referenceRect = nil
        }
        showReference = false
    }

    /// Stores a fabric photo and returns its ID.
    func importFabricPhoto() -> String? {
        guard let url = openImagePanel(message: "Choose a photo of fabric") else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let image = ImageLoader.image(at: url, maxPixelSize: 1024),
              let data = ImageLoader.encode(image, as: .jpeg, quality: 0.85)
        else {
            showError("That file couldn't be opened as a picture.")
            return nil
        }
        let id = UUID().uuidString
        modify("Add Fabric Photo") { $0.images[id] = data }
        return id
    }

    func chooseFabricPhoto() {
        guard hasSelection, let id = importFabricPhoto() else { return }
        updateSelectedFabric("Use Fabric Photo") { f in
            f.style = .image
            f.imageID = id
            f.angle = 0
        }
    }

    // MARK: Export

    func exportPicture() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Quilt.png"
        panel.message = "Save a picture of the quilt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let longest = max(pattern.width, pattern.height, 1)
        let ppu = min(40, 6000 / longest)
        guard let image = QuiltRenderer().renderImage(pattern, pixelsPerUnit: ppu),
              let data = ImageLoader.encode(image, as: .png)
        else {
            showError("The picture couldn't be made.")
            return
        }
        do {
            try data.write(to: url)
        } catch {
            showError(error.localizedDescription)
        }
    }

    // MARK: Clipboard

    private struct Clip: Codable {
        var pieces: [Piece]
        var images: [String: Data]
    }

    static let pasteboardType = NSPasteboard.PasteboardType("com.quiltpreview.pieces")

    func copySelection() {
        let pieces = selectedPieces
        guard !pieces.isEmpty else { return }
        let used = Set(pieces.compactMap(\.fabric.imageID))
        let clip = Clip(pieces: pieces, images: pattern.images.filter { used.contains($0.key) })
        guard let data = try? JSONEncoder().encode(clip) else { return }
        let board = NSPasteboard.general
        board.clearContents()
        board.setData(data, forType: Self.pasteboardType)
    }

    /// Pastes copied pieces into the block, or starts importing a pasted screenshot.
    func paste() {
        guard currentBlockID != nil,
              let data = NSPasteboard.general.data(forType: Self.pasteboardType),
              let clip = try? JSONDecoder().decode(Clip.self, from: data)
        else {
            if clipboardHasPicture { importFromClipboard() }
            return
        }
        let g = pattern.gridSize
        let pieces = clip.pieces.map { piece in
            Piece(points: piece.points.map { CGPoint(x: $0.x + g, y: $0.y + g) }, fabric: piece.fabric)
        }
        var ids = Set<UUID>()
        modify("Paste") { p in
            p.images.merge(clip.images) { current, _ in current }
            if let id = currentBlockID { p.updateBlock(id) { ids = $0.add(pieces) } }
        }
        selection = ids
    }

    // MARK: Panels

    private func openImagePanel(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = message
        return panel.runModal() == .OK ? panel.url : nil
    }

    func showError(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.runModal()
    }
}
