import QuiltKit
import SwiftUI

struct InspectorView: View {
    @ObservedObject var controller: EditorController

    var body: some View {
        Form {
            if controller.hasSelection {
                SelectionInspector(controller: controller)
            } else {
                QuiltInspector(controller: controller)
            }
        }
        .formStyle(.grouped)
    }
}

private let inchFormat = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...3))

private func inchField(_ label: String, _ value: Binding<Double>) -> some View {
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
            }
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

struct QuiltInspector: View {
    @ObservedObject var controller: EditorController
    private let gridSizes: [Double] = [0.25, 0.5, 1, 1.5, 2, 3, 4, 6]

    var body: some View {
        let pattern = controller.pattern
        Section("Quilt Size") {
            inchField("Width", patternBinding(\.width, "Change Quilt Width"))
            inchField("Height", patternBinding(\.height, "Change Quilt Height"))
            Button("Fit Quilt to Pieces") { controller.fitQuiltToPieces() }
                .disabled(pattern.pieces.isEmpty)
        }

        Section("Colors") {
            ColorPicker("Background", selection: colorBinding(\.background, "Change Background"), supportsOpacity: false)
            Toggle("Show seams", isOn: patternBinding(\.showSeams, "Show Seams"))
            if pattern.showSeams {
                ColorPicker("Seam color", selection: colorBinding(\.seamColor, "Change Seam Color"))
                LabeledContent("Seam width") {
                    Slider(value: patternBinding(\.seamWidth, "Change Seam Width"), in: 0.5...4)
                }
            }
        }

        Section("Grid") {
            Toggle("Show grid", isOn: $controller.showGrid)
            Toggle("Snap to grid", isOn: $controller.snapToGrid)
            Picker("Spacing", selection: patternBinding(\.gridSize, "Change Grid")) {
                ForEach(gridSizes, id: \.self) { Text(Self.label(for: $0)).tag($0) }
            }
        }

        if pattern.referenceImageID != nil {
            Section("Original Picture") {
                Toggle("Lay picture over quilt", isOn: $controller.showReference)
                LabeledContent("Opacity") {
                    Slider(value: $controller.referenceOpacity, in: 0.1...1)
                }
                Button("Remove Picture", role: .destructive) { controller.removeReferencePhoto() }
            }
        }

        Section("Tips") {
            Text("""
            Click a piece to select it; Shift-click to add more. Drag across empty space to select a group. \
            Option-drag a piece to copy it. Scroll to move around; pinch or ⌘-scroll to zoom.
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

    private func colorBinding(_ key: WritableKeyPath<QuiltPattern, RGBA>, _ name: String) -> Binding<CGColor> {
        Binding(
            get: { controller.pattern[keyPath: key].cgColor },
            set: { value in controller.modify(name, coalesce: name) { $0[keyPath: key] = RGBA(cgColor: value) } }
        )
    }
}
