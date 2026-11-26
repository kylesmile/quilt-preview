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

    var body: some View {
        NavigationSplitView {
            LibrarySidebar(controller: controller)
                .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 340)
        } detail: {
            ZStack {
                QuiltCanvas(controller: controller)
                if controller.pattern.pieces.isEmpty {
                    EmptyStateView(controller: controller)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                controller.beginImport(from: url)
                return true
            }
            .inspector(isPresented: $showInspector) {
                InspectorView(controller: controller)
                    .inspectorColumnWidth(min: 270, ideal: 300, max: 420)
            }
        }
        .toolbar { toolbar }
        .sheet(item: $controller.importItem) { item in
            ImportSheet(item: item) { result, data, replace in
                controller.applyImport(result, referenceData: data, replace: replace)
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
            Picker("Tool", selection: $controller.tool) {
                Label("Select", systemImage: "cursorarrow").tag(Tool.select)
                Label("Draw Shape", systemImage: "pencil.and.outline").tag(Tool.draw)
            }
            .pickerStyle(.segmented)
            .help("Select and move pieces (V), or click corner by corner to draw a new shape (P)")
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
            .help("Turn a screenshot of a quilt pattern into pieces")
            Toggle(isOn: $controller.showGrid) { Label("Grid", systemImage: "squareshape.split.3x3") }
                .help("Show the grid")
            Toggle(isOn: $controller.snapToGrid) { Label("Snap", systemImage: "scope") }
                .help("Snap to the grid while dragging. Hold ⌘ to drag freely.")
            if controller.pattern.referenceImageID != nil {
                Toggle(isOn: $controller.showReference) { Label("Photo", systemImage: "photo") }
                    .help("Lay the original picture over the quilt")
            }
            Button { controller.canvasCommands.send(.fit) } label: {
                Label("Zoom to Fit", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .help("Zoom to fit")
            Button { controller.exportPicture() } label: {
                Label("Export Picture", systemImage: "square.and.arrow.up")
            }
            .help("Save a picture of the quilt")
            Button { showInspector.toggle() } label: {
                Label("Inspector", systemImage: "sidebar.right")
            }
            .help("Show or hide the inspector")
        }
    }
}

struct EmptyStateView: View {
    @ObservedObject var controller: EditorController

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.grid.3x3.fill")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("Start your quilt")
                .font(.title2.bold())
            Text("Paste a screenshot of a quilt pattern (take one with ⌃⇧⌘4), or add shapes and blocks from the sidebar.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 300)
            HStack {
                Button("Paste Screenshot") { controller.importFromClipboard() }
                    .buttonStyle(.borderedProminent)
                Button("Choose a Picture…") { controller.choosePattern() }
                Button("Add a Nine Patch") { controller.addBlock(.ninePatch) }
            }
        }
        .padding(28)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(radius: 8, y: 2)
    }
}

struct RepeatSheet: View {
    @ObservedObject var controller: EditorController
    @Environment(\.dismiss) private var dismiss
    @State private var rows = 3
    @State private var columns = 3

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
