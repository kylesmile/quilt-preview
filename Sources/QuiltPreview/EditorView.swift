import QuiltKit
import SwiftUI

struct EditorView: View {
    @ObservedObject var document: QuiltDocument
    @StateObject private var controller: EditorController
    @Environment(\.undoManager) private var undoManager
    @State private var showInspector = true

    init(document: QuiltDocument) {
        self.document = document
        _controller = StateObject(wrappedValue: EditorController(document: document))
    }

    private var isLayout: Bool { controller.mode == .layout }

    var body: some View {
        NavigationSplitView {
            LibrarySidebar(controller: controller)
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 340)
        } detail: {
            Group {
                if isLayout {
                    LayoutCanvas(controller: controller)
                } else {
                    BlockCanvas(controller: controller)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                controller.beginImport(from: url)
                return true
            }
            .inspector(isPresented: $showInspector) {
                InspectorView(controller: controller)
                    .inspectorColumnWidth(min: 280, ideal: 310, max: 420)
            }
        }
        .navigationSubtitle(isLayout ? "Quilt Layout" : (controller.currentBlock?.name ?? ""))
        .toolbar { toolbar }
        .sheet(item: $controller.importItem) { item in
            ImportSheet(
                item: item,
                blockSize: controller.pattern.blockSize,
                blockName: item.blockID.flatMap { controller.pattern.block($0)?.name }
            ) { result, data, replace in
                controller.applyImport(result, referenceData: data, into: item.blockID, replace: replace)
            }
        }
        .sheet(isPresented: $controller.showingRepeat) {
            RepeatSheet(controller: controller)
        }
        .focusedSceneObject(controller)
        .onAppear { controller.undoManager = undoManager }
        .onChange(of: undoManager) { _, manager in controller.undoManager = manager }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            if !isLayout {
                Picker("Tool", selection: $controller.tool) {
                    Label("Select", systemImage: "cursorarrow").tag(Tool.select)
                    Label("Draw Shape", systemImage: "pencil.and.outline").tag(Tool.draw)
                    Label("Cut", systemImage: "scissors").tag(Tool.cut)
                }
                .pickerStyle(.segmented)
                .help("Select and move pieces (V), click corner by corner to draw a new shape (P), or drag a line to cut pieces along it (K)")
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Button("Choose a Picture…") { controller.choosePattern() }
                Button("Paste Screenshot") { controller.importFromClipboard() }
            } label: {
                Label("Import Pattern", systemImage: "photo.badge.plus")
            } primaryAction: {
                controller.choosePattern()
            }
            .help(isLayout
                ? "Make a new block from a screenshot of a quilt pattern"
                : "Trace this block from a screenshot of a quilt pattern")
            if !isLayout {
                Toggle(isOn: $controller.showGrid) { Label("Grid", systemImage: "squareshape.split.3x3") }
                    .help("Show the grid")
                Toggle(isOn: $controller.snapToGrid) { Label("Snap", systemImage: "scope") }
                    .help("Snap to the grid while dragging. Hold ⌘ to drag freely.")
                Toggle(isOn: $controller.showNeighbors) { Label("Neighbors", systemImage: "square.grid.3x3.middle.filled") }
                    .help("Show faint copies of the block around it")
                if controller.currentBlock?.referenceImageID != nil {
                    Toggle(isOn: $controller.showReference) { Label("Picture", systemImage: "photo") }
                        .help("Lay the traced picture over the block")
                }
            }
            Button { controller.canvasCommands.send(.fit) } label: {
                Label("Zoom to Fit", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .help("Zoom to fit")
            Button { controller.exportPicture() } label: {
                Label("Export Picture", systemImage: "square.and.arrow.up")
            }
            .help("Save a picture of the whole quilt")
            Button { showInspector.toggle() } label: {
                Label("Inspector", systemImage: "sidebar.right")
            }
            .help("Show or hide the inspector")
        }
    }
}

struct RepeatSheet: View {
    @ObservedObject var controller: EditorController
    @Environment(\.dismiss) private var dismiss
    @State private var rows = 2
    @State private var columns = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Repeat Selection").font(.headline)
            Text("Copies the selected pieces into a grid, edge to edge.")
                .foregroundStyle(.secondary)
            Form {
                Stepper("Rows: \(rows)", value: $rows, in: 1...30)
                Stepper("Columns: \(columns)", value: $columns, in: 1...30)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Repeat") {
                    controller.repeatSelection(rows: rows, columns: columns)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 320)
    }
}
