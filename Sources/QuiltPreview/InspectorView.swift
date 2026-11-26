import QuiltKit
import SwiftUI

struct InspectorView: View {
    @ObservedObject var controller: EditorController

    var body: some View {
        Form {
            if controller.mode == .layout {
                LayoutInspector(controller: controller)
            } else if controller.hasSelection {
                SelectionInspector(controller: controller)
            } else if let block = controller.currentBlock {
                BlockInspector(controller: controller, block: block)
            }
        }
        .formStyle(.grouped)
    }
}

let inchFormat = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...3))

func inchField(_ label: String, _ value: Binding<Double>) -> some View {
    LabeledContent(label) {
        HStack(spacing: 4) {
            TextField(label, value: value, format: inchFormat)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 80)
            Text("in").foregroundStyle(.secondary)
        }
    }
}

/// Style, colors and print size for one fabric.
struct FabricEditor: View {
    @Binding var fabric: Fabric
    let images: [String: Data]
    var choosePhoto: (() -> String?)?

    var body: some View {
        HStack(alignment: .top) {
            FabricSwatch(fabric: fabric, images: images, inches: 4)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading) {
                Picker("Style", selection: $fabric.style) {
                    ForEach(FabricStyle.allCases.filter { $0 != .image || fabric.imageID != nil }) {
                        Text($0.displayName).tag($0)
                    }
                }
                .labelsHidden()
                HStack {
                    if fabric.style != .image {
                        ColorPicker("Main color", selection: color(\.primary), supportsOpacity: false)
                            .labelsHidden()
                    }
                    if fabric.style.usesSecondaryColor {
                        ColorPicker("Print color", selection: color(\.secondary), supportsOpacity: false)
                            .labelsHidden()
                    }
                    if fabric.style.hasPrint {
                        Slider(value: $fabric.scale, in: 0.25...6)
                            .help("Print size")
                    }
                    if let choosePhoto {
                        Button {
                            if let id = choosePhoto() {
                                fabric.style = .image
                                fabric.imageID = id
                            }
                        } label: {
                            Image(systemName: "photo")
                        }
                        .help("Use a photo of fabric")
                    }
                }
            }
        }
    }

    private func color(_ key: WritableKeyPath<Fabric, RGBA>) -> Binding<CGColor> {
        Binding(get: { fabric[keyPath: key].cgColor }, set: { fabric[keyPath: key] = RGBA(cgColor: $0) })
    }
}

// MARK: - Pieces

struct SelectionInspector: View {
    @ObservedObject var controller: EditorController

    private var fabric: Fabric { controller.selectedPieces.first?.fabric ?? .standard }
    private var bounds: CGRect { controller.selectionBounds ?? .zero }
    private let presetColumns = [GridItem(.adaptive(minimum: 34), spacing: 6)]

    var body: some View {
        let count = controller.selectedPieces.count
        Section {
            HStack {
                Text(count == 1 ? "1 piece selected" : "\(count) pieces selected").font(.headline)
                Spacer()
                Button("Deselect") { controller.selection = [] }
            }
        }

        Section("Fabric") {
            FabricSwatch(fabric: fabric, images: controller.pattern.images, inches: 6)
                .frame(height: 70)
            Picker("Style", selection: fabricBinding(\.style, "Change Fabric Style")) {
                ForEach(FabricStyle.allCases) { Text($0.displayName).tag($0) }
            }
            if fabric.style != .image {
                ColorPicker("Main color", selection: colorBinding(\.primary, "Change Color"), supportsOpacity: false)
            }
            if fabric.style.usesSecondaryColor {
                ColorPicker("Print color", selection: colorBinding(\.secondary, "Change Print Color"), supportsOpacity: false)
            }
            if fabric.style.hasPrint {
                LabeledContent("Print size") {
                    Slider(value: fabricBinding(\.scale, "Change Print Size"), in: 0.25...6)
                }
                LabeledContent("Print angle") {
                    Slider(value: fabricBinding(\.angle, "Turn Print"), in: 0...180)
                }
            }
            Button(fabric.style == .image ? "Choose Another Fabric Photo…" : "Use a Photo of Fabric…") {
                controller.chooseFabricPhoto()
            }
        }

        Section("Fabric Presets") {
            LazyVGrid(columns: presetColumns, spacing: 6) {
                ForEach(Fabric.presets.indices, id: \.self) { i in
                    Button { controller.applyFabric(Fabric.presets[i]) } label: {
                        FabricSwatch(fabric: Fabric.presets[i], images: [:], inches: 3)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                    .help(Fabric.presets[i].style.displayName)
                }
            }
        }

        Section("Size and Position") {
            inchField("Width", Binding(get: { Double(bounds.width) }, set: { controller.resizeSelection(width: $0) }))
            inchField("Height", Binding(get: { Double(bounds.height) }, set: { controller.resizeSelection(height: $0) }))
            inchField("Left", Binding(get: { Double(bounds.minX) }, set: { controller.moveSelection(x: $0) }))
            inchField("Top", Binding(get: { Double(bounds.minY) }, set: { controller.moveSelection(y: $0) }))
            HStack {
                iconButton("rotate.left", "Rotate left 90°") { controller.rotateSelection(by: -90) }
                iconButton("rotate.right", "Rotate right 90°") { controller.rotateSelection(by: 90) }
                Button("45°") { controller.rotateSelection(by: 45) }.help("Rotate 45°")
                iconButton("arrow.left.and.right.righttriangle.left.righttriangle.right", "Flip left to right") {
                    controller.flipSelection(horizontally: true)
                }
                iconButton("arrow.up.and.down.righttriangle.up.righttriangle.down", "Flip top to bottom") {
                    controller.flipSelection(horizontally: false)
                }
            }
            HStack {
                Button("Smaller") { controller.scaleSelection(by: 0.9) }
                Button("Larger") { controller.scaleSelection(by: 1.1) }
                Button("Snap to Grid") { controller.snapCornersToGrid() }
                    .help("Move every corner of the selected pieces to the nearest grid point")
            }
        }

        Section("Cut") {
            Button("Cut Out Shape") { controller.cutOutSelection() }
                .help("The top selected piece cuts its shape out of the pieces under it")
            Button("Join Pieces") { controller.joinSelection() }
                .disabled(count < 2)
                .help("Merge the selected pieces into one")
            Text("Cut Out Shape: the top selected piece cuts its shape out of the pieces beneath it. To slice pieces along a straight line, pick the Cut tool (K) and drag across them; hold Shift for straight or 45° lines.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }

        Section("Reshape") {
            Text("Drag a corner handle to reshape. Double-click an edge to add a corner. Option-click a corner to remove it. Hold ⌘ while dragging to turn off snapping.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }

        Section("Arrange") {
            Button("Duplicate") { controller.duplicateSelection() }
            Button("Repeat in a Grid…") { controller.showingRepeat = true }
            Button("Bring to Front") { controller.bringSelectionToFront() }
            Button("Send to Back") { controller.sendSelectionToBack() }
            Button("Delete", role: .destructive) { controller.deleteSelection() }
        }
    }

    private func iconButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }.help(help)
    }

    private func fabricBinding<T>(_ key: WritableKeyPath<Fabric, T>, _ name: String) -> Binding<T> {
        Binding(
            get: { fabric[keyPath: key] },
            set: { value in controller.updateSelectedFabric(name) { $0[keyPath: key] = value } }
        )
    }

    private func colorBinding(_ key: WritableKeyPath<Fabric, RGBA>, _ name: String) -> Binding<CGColor> {
        Binding(
            get: { fabric[keyPath: key].cgColor },
            set: { value in controller.updateSelectedFabric(name) { $0[keyPath: key] = RGBA(cgColor: value) } }
        )
    }
}

// MARK: - Block

struct BlockInspector: View {
    @ObservedObject var controller: EditorController
    let block: Block
    private let gridSizes: [Double] = [0.25, 0.5, 1, 1.5, 2, 3, 4, 6]

    var body: some View {
        let pattern = controller.pattern
        Section("Block") {
            TextField("Name", text: Binding(get: { block.name }, set: { controller.renameBlock(block.id, to: $0) }))
            inchField("Size", Binding(get: { pattern.blockSize }, set: { if $0 > 0 { controller.setBlockSize($0) } }))
            Text("Every block in the quilt is the same size. Changing it scales all of them.")
                .font(.caption)
                .foregroundStyle(.secondary)
            let uses = pattern.uses(of: block.id)
            LabeledContent("In the quilt", value: uses == 0 ? "Not yet" : uses == 1 ? "Once" : "\(uses) times")
            Button("Fill Quilt With This Block") { controller.fillQuilt(with: block.id) }
            Button("See Quilt Layout") { controller.mode = .layout }
        }

        Section("Grid") {
            Toggle("Show grid", isOn: $controller.showGrid)
            Toggle("Snap to grid", isOn: $controller.snapToGrid)
            Picker("Spacing", selection: patternBinding(\.gridSize, "Change Grid")) {
                ForEach(gridSizes, id: \.self) { Text(Self.label(for: $0)).tag($0) }
            }
            Toggle("Show neighbouring blocks", isOn: $controller.showNeighbors)
            Button("Snap All Corners to Grid") { controller.snapCornersToGrid() }
                .disabled(block.pieces.isEmpty)
                .help("Move every corner in this block to the nearest grid point")
        }

        if block.referenceImageID != nil {
            Section("Traced Picture") {
                Toggle("Lay picture over block", isOn: $controller.showReference)
                LabeledContent("Opacity") {
                    Slider(value: $controller.referenceOpacity, in: 0.1...1)
                }
                Button("Remove Picture", role: .destructive) { controller.removeReferencePicture() }
            }
        }

        Section("Getting Started") {
            Text("""
            Build the block from shapes in the sidebar, draw your own with the Draw tool (P), \
            or start from a ready-made block. Paste a screenshot of a pattern (⇧⌘V) to trace one.

            Click a piece to select it; Shift-click to add more. Option-drag copies a piece. \
            Scroll to move around; pinch or ⌘-scroll to zoom.
            """)
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }

    static func label(for size: Double) -> String {
        switch size {
        case 0.25: "¼ in"
        case 0.5: "½ in"
        case 1.5: "1½ in"
        default: "\(Int(size)) in"
        }
    }

    private func patternBinding<T>(_ key: WritableKeyPath<QuiltPattern, T>, _ name: String) -> Binding<T> {
        Binding(
            get: { controller.pattern[keyPath: key] },
            set: { value in controller.modify(name, coalesce: name) { $0[keyPath: key] = value } }
        )
    }
}

// MARK: - Quilt layout

struct LayoutInspector: View {
    @ObservedObject var controller: EditorController

    var body: some View {
        let pattern = controller.pattern
        let layout = pattern.layout

        Section("Quilt") {
            Stepper("\(layout.columns) blocks across", value: Binding(
                get: { layout.columns }, set: { controller.resizeLayout(columns: $0) }
            ), in: 1...30)
            Stepper("\(layout.rows) blocks down", value: Binding(
                get: { layout.rows }, set: { controller.resizeLayout(rows: $0) }
            ), in: 1...30)
            inchField("Block size", Binding(get: { pattern.blockSize }, set: { if $0 > 0 { controller.setBlockSize($0) } }))
            LabeledContent("Finished size", value: String(format: "%g × %g in", pattern.width, pattern.height))
        }

        if !controller.cellSelection.isEmpty {
            selectedSquares(pattern)
        }

        Section("Arrange Blocks") {
            Menu("Fill Every Square With") {
                ForEach(pattern.blocks) { block in
                    Button(block.name) { controller.fillQuilt(with: block.id) }
                }
            }
            if pattern.blocks.count > 1 {
                Menu("Checkerboard") {
                    ForEach(pattern.blocks) { first in
                        ForEach(pattern.blocks.filter { $0.id != first.id }) { second in
                            Button("\(first.name) and \(second.name)") { controller.checkerboard(first.id, second.id) }
                        }
                    }
                }
            }
            Button("Turn Every Other Block") { controller.turnAlternateSquares() }
            Button("Turn Blocks to Meet in Fours") { controller.turnInRings() }
            Text("Drag a block from the sidebar onto a square to place it. Double-click a block to edit it. R turns, F flips, Delete empties.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }

        Section("Sashing") {
            inchField("Width", Binding(
                get: { layout.sashingWidth },
                set: { w in controller.modify("Change Sashing", coalesce: "sashing-width") { $0.layout.sashingWidth = max(0, w) } }
            ))
            if layout.sashingWidth > 0 {
                FabricEditor(fabric: Binding(
                    get: { layout.sashingFabric },
                    set: { f in controller.modify("Change Sashing", coalesce: "sashing-fabric") { $0.layout.sashingFabric = f } }
                ), images: pattern.images, choosePhoto: controller.importFabricPhoto)
            }
        }

        Section("Border") {
            inchField("Width", Binding(
                get: { layout.borderWidth },
                set: { w in controller.modify("Change Border", coalesce: "border-width") { $0.layout.borderWidth = max(0, w) } }
            ))
            if layout.borderWidth > 0 {
                FabricEditor(fabric: Binding(
                    get: { layout.borderFabric },
                    set: { f in controller.modify("Change Border", coalesce: "border-fabric") { $0.layout.borderFabric = f } }
                ), images: pattern.images, choosePhoto: controller.importFabricPhoto)
            }
        }

        Section("Fabrics in This Quilt") {
            Text("Changing a fabric here changes it everywhere it's used.")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(Array(pattern.quiltPalette.enumerated()), id: \.offset) { index, entry in
                FabricEditor(fabric: Binding(
                    get: { entry.fabric },
                    set: { controller.replaceFabric(entry.fabric, with: $0, key: "palette-\(index)") }
                ), images: pattern.images, choosePhoto: controller.importFabricPhoto)
            }
        }

        Section("Background and Seams") {
            ColorPicker("Background", selection: colorBinding(\.background, "Change Background"), supportsOpacity: false)
            Toggle("Show seams", isOn: patternBinding(\.showSeams, "Show Seams"))
            if pattern.showSeams {
                ColorPicker("Seam color", selection: colorBinding(\.seamColor, "Change Seam Color"))
                LabeledContent("Seam width") {
                    Slider(value: patternBinding(\.seamWidth, "Change Seam Width"), in: 0.5...4)
                }
            }
        }
    }

    @ViewBuilder
    private func selectedSquares(_ pattern: QuiltPattern) -> some View {
        let count = controller.cellSelection.count
        let placements = controller.selectedPlacements
        let shared = Set(placements.map { $0?.blockID })
        Section(count == 1 ? "Selected Square" : "\(count) Selected Squares") {
            Picker("Block", selection: Binding<UUID?>(
                get: { shared.count == 1 ? shared.first ?? nil : nil },
                set: { controller.place($0) }
            )) {
                Text("Empty").tag(UUID?.none)
                ForEach(pattern.blocks) { Text($0.name).tag(Optional($0.id)) }
            }
            HStack {
                Button { controller.turnCells(-1) } label: { Image(systemName: "rotate.left") }
                    .help("Turn left")
                Button { controller.turnCells(1) } label: { Image(systemName: "rotate.right") }
                    .help("Turn right (R)")
                Button { controller.flipCells() } label: {
                    Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                }
                .help("Flip left to right (F)")
                Spacer()
                if shared.count == 1, let id = shared.first ?? nil {
                    Button("Edit Block") { controller.edit(block: id) }
                }
            }
        }
    }

    private func patternBinding<T>(_ key: WritableKeyPath<QuiltPattern, T>, _ name: String) -> Binding<T> {
        Binding(
            get: { controller.pattern[keyPath: key] },
            set: { value in controller.modify(name, coalesce: name) { $0[keyPath: key] = value } }
        )
    }

    private func colorBinding(_ key: WritableKeyPath<QuiltPattern, RGBA>, _ name: String) -> Binding<CGColor> {
        Binding(
            get: { controller.pattern[keyPath: key].cgColor },
            set: { value in controller.modify(name, coalesce: name) { $0[keyPath: key] = RGBA(cgColor: value) } }
        )
    }
}
