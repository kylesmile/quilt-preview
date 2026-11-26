import AppKit
import Combine
import QuiltKit
import SwiftUI
import UniformTypeIdentifiers

enum Tool: String {
    case select, draw
}

enum CanvasCommand {
    case fit, zoomIn, zoomOut
}

struct ImportItem: Identifiable {
    let id = UUID()
    let image: CGImage
    let data: Data
}

/// Everything one document window needs: the document, what is selected, view toggles,
/// and every edit, each registered for undo.
@MainActor
final class EditorController: ObservableObject {
    let document: QuiltDocument
    var undoManager: UndoManager?

    @Published var selection: Set<UUID> = [] {
        didSet { coalesceKey = nil }
    }
    @Published var tool: Tool = .select
    @Published var showGrid = true
    @Published var snapToGrid = true
    @Published var showReference = false
    @Published var referenceOpacity = 0.5
    @Published var showingRepeat = false
    @Published var importItem: ImportItem?

    let canvasCommands = PassthroughSubject<CanvasCommand, Never>()
    /// Middle of the visible canvas, in quilt units. The canvas keeps it current.
    var visibleCenter: CGPoint?

    private var documentObserver: AnyCancellable?
    private var liveSnapshot: QuiltPattern?
    private var coalesceKey: String?
    private var coalesceTime = Date.distantPast
    private var nextShapeFabric = 0

    init(document: QuiltDocument) {
        self.document = document
        documentObserver = document.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    var pattern: QuiltPattern { document.pattern }
    var selectedPieces: [Piece] { pattern.pieces(in: selection) }
    var hasSelection: Bool { !selectedPieces.isEmpty }
    var selectionBounds: CGRect? { pattern.bounds(of: selection) }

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

    func liveUpdate(_ change: (inout QuiltPattern) -> Void) {
        change(&document.pattern)
    }

    func endLiveEdit(_ name: String) {
        defer { liveSnapshot = nil }
        guard let snapshot = liveSnapshot, snapshot != document.pattern else { return }
        registerUndo(restoring: snapshot, name: name)
    }

    // MARK: Selection

    func selectAll() { selection = Set(pattern.pieces.map(\.id)) }

    func toggleSelection(_ id: UUID) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    // MARK: Adding

    private var insertionCenter: CGPoint {
        let quilt = CGRect(x: 0, y: 0, width: pattern.width, height: pattern.height)
        if let c = visibleCenter, quilt.insetBy(dx: -pattern.width, dy: -pattern.height).contains(c) { return c }
        return CGPoint(x: quilt.midX, y: quilt.midY)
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
        let size = max(4, pattern.gridSize * 4)
        let points = gridAligned(kind.points(size: size, center: insertionCenter))
        addPiece(points: points, name: "Add \(kind.displayName)")
    }

    func addPiece(points: [CGPoint], name: String = "Draw Shape") {
        let piece = Piece(points: points, fabric: takeShapeFabric())
        modify(name) { $0.add([piece]) }
        selection = [piece.id]
    }

    func addBlock(_ kind: BlockKind) {
        let size = 12.0
        let c = insertionCenter
        let origin = Geometry.snap(CGPoint(x: c.x - size / 2, y: c.y - size / 2), toGrid: pattern.gridSize)
        let pieces = kind.pieces(origin: origin, size: size)
        var ids = Set<UUID>()
        modify("Add \(kind.displayName)") { ids = $0.add(pieces) }
        selection = ids
    }

    // MARK: Editing the selection

    func deleteSelection(name: String = "Delete") {
        let ids = selection
        guard !ids.isEmpty else { return }
        modify(name) { $0.remove(ids) }
        selection = []
    }

    func duplicateSelection() {
        let ids = selection
        guard !ids.isEmpty else { return }
        let g = pattern.gridSize
        var copies = Set<UUID>()
        modify("Duplicate") { copies = $0.duplicate(ids, offset: CGVector(dx: g, dy: g)) }
        selection = copies
    }

    /// Duplicates in place during an Option-drag. Call between begin/endLiveEdit.
    func liveDuplicateSelection() {
        let ids = selection
        var copies = Set<UUID>()
        liveUpdate { copies = $0.duplicate(ids, offset: .zero) }
        selection = copies
    }

    func rotateSelection(by degrees: Double) {
        let ids = selection
        modify("Rotate") { $0.rotate(ids, degrees: degrees) }
    }

    func flipSelection(horizontally: Bool) {
        let ids = selection
        modify(horizontally ? "Flip Horizontally" : "Flip Vertically") { $0.flip(ids, horizontally: horizontally) }
    }

    func resizeSelection(width: Double? = nil, height: Double? = nil) {
        let ids = selection
        modify("Resize", coalesce: "resize") { $0.resize(ids, width: width, height: height) }
    }

    func scaleSelection(by factor: Double) {
        let ids = selection
        modify("Resize", coalesce: "scale") { $0.scale(ids, by: factor) }
    }

    func moveSelection(x: Double? = nil, y: Double? = nil) {
        let ids = selection
        modify("Move", coalesce: "move") { $0.move(ids, x: x, y: y) }
    }

    func nudgeSelection(dx: Double, dy: Double) {
        let ids = selection
        modify("Nudge", coalesce: "nudge") { $0.translate(ids, by: CGVector(dx: dx, dy: dy)) }
    }

    func bringSelectionToFront() {
        let ids = selection
        modify("Bring to Front") { $0.bringToFront(ids) }
    }

    func sendSelectionToBack() {
        let ids = selection
        modify("Send to Back") { $0.sendToBack(ids) }
    }

    func repeatSelection(rows: Int, columns: Int) {
        let ids = selection
        var all = ids
        modify("Repeat") { all = $0.repeatPieces(ids, rows: rows, columns: columns) }
        selection = all
    }

    func removeVertex(of id: UUID, at index: Int) {
        modify("Remove Corner") { $0.removeVertex(of: id, at: index) }
    }

    func updateSelectedFabric(_ name: String, _ change: (inout Fabric) -> Void) {
        let ids = selection
        modify(name, coalesce: name) { $0.updateFabric(of: ids, change) }
    }

    func applyFabric(_ fabric: Fabric) {
        let ids = selection
        modify("Apply Fabric") { $0.updateFabric(of: ids) { $0 = fabric } }
    }

    func fitQuiltToPieces() {
        modify("Fit Quilt to Pieces") { $0.fitToPieces() }
        canvasCommands.send(.fit)
    }

    // MARK: Importing patterns

    func choosePattern() {
        guard let url = openImagePanel(message: "Choose a screenshot or picture of a quilt pattern") else { return }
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
        importItem = ImportItem(image: image, data: data)
    }

    func applyImport(_ result: ExtractionResult, referenceData: Data, replace: Bool) {
        let refID = UUID().uuidString
        let rect = CGRect(origin: .zero, size: result.size)
        modify(replace ? "Replace with Pattern Pieces" : "Add Pattern Pieces") { p in
            if replace {
                p.pieces = result.pieces
                p.width = (Double(result.size.width) * 100).rounded() / 100
                p.height = (Double(result.size.height) * 100).rounded() / 100
            } else {
                p.add(result.pieces)
            }
            if replace || p.referenceImageID == nil {
                p.images[refID] = referenceData
                p.referenceImageID = refID
                p.referenceRect = rect
            }
        }
        selection = []
        canvasCommands.send(.fit)
    }

    func removeReferencePhoto() {
        modify("Remove Picture") { p in
            p.referenceImageID = nil
            p.referenceRect = nil
        }
        showReference = false
    }

    func chooseFabricPhoto() {
        guard hasSelection, let url = openImagePanel(message: "Choose a photo of fabric") else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let image = ImageLoader.image(at: url, maxPixelSize: 1024),
              let data = ImageLoader.encode(image, as: .jpeg, quality: 0.85)
        else {
            showError("That file couldn't be opened as a picture.")
            return
        }
        let id = UUID().uuidString
        let ids = selection
        modify("Use Fabric Photo") { p in
            p.images[id] = data
            p.updateFabric(of: ids) { f in
                f.style = .image
                f.imageID = id
                f.angle = 0
            }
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
        if let image = QuiltRenderer().renderImage(Self.clipPattern(pieces, images: clip.images), pixelsPerUnit: 30),
           let png = ImageLoader.encode(image, as: .png) {
            board.setData(png, forType: .png)
        }
    }

    /// Pastes copied pieces, or starts importing a pasted screenshot.
    func paste() {
        guard let data = NSPasteboard.general.data(forType: Self.pasteboardType),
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
            ids = p.add(pieces)
        }
        selection = ids
    }

    private static func clipPattern(_ pieces: [Piece], images: [String: Data]) -> QuiltPattern {
        var p = QuiltPattern(pieces: pieces, images: images)
        p.fitToPieces()
        p.background = RGBA(1, 1, 1, 0)
        return p
    }

    // MARK: Panels

    private func openImagePanel(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = message
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func showError(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.runModal()
    }
}
