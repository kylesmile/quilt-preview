import QuiltKit
import SwiftUI

struct LibrarySidebar: View {
    @ObservedObject var controller: EditorController
    private let columns = [GridItem(.adaptive(minimum: 60), spacing: 4)]

    private var selection: Binding<EditorMode?> {
        Binding(get: { controller.mode }, set: { if let mode = $0 { controller.mode = mode } })
    }

    var body: some View {
        List(selection: selection) {
            Section("Quilt") {
                Label("Quilt Layout", systemImage: "square.grid.3x3")
                    .tag(EditorMode.layout)
            }

            Section("Blocks") {
                ForEach(controller.pattern.blocks) { block in
                    blockRow(block)
                        .tag(EditorMode.block(block.id))
                }
                Button { controller.newBlock() } label: {
                    Label("New Block", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .help("Start a new, empty block")
            }

            if controller.currentBlockID != nil {
                Section("Shapes") {
                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(ShapeKind.allCases) { kind in
                            Button { controller.addShape(kind) } label: {
                                VStack(spacing: 3) {
                                    ShapeIcon(kind: kind).frame(width: 30, height: 30)
                                    Text(kind.displayName)
                                        .font(.caption2)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Add a \(kind.displayName.lowercased()) to the block")
                        }
                    }
                }
            }

            Section(controller.currentBlockID == nil ? "Start a Block From" : "Ready-Made Blocks") {
                ForEach(BlockKind.allCases) { kind in
                    Button { controller.addReadyMade(kind) } label: {
                        HStack {
                            BlockPreview(kind: kind).frame(width: 26, height: 26)
                            Text(kind.displayName)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(controller.currentBlockID == nil
                        ? "Make a new \(kind.displayName) block"
                        : "Add a \(kind.displayName) filling this block")
                }
            }

            if let block = controller.currentBlock {
                Section("Fabrics in This Block") {
                    let palette = block.palette
                    if palette.isEmpty {
                        Text("None yet").foregroundStyle(.secondary)
                    } else {
                        Text("Click a fabric to select every piece cut from it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(palette) { entry in
                        Button { controller.selection = Set(entry.pieceIDs) } label: {
                            HStack {
                                FabricSwatch(fabric: entry.fabric, images: controller.pattern.images, inches: 2)
                                    .frame(width: 26, height: 26)
                                Text(entry.pieceIDs.count == 1 ? "1 piece" : "\(entry.pieceIDs.count) pieces")
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func blockRow(_ block: Block) -> some View {
        HStack {
            BlockThumbnail(block: block, pattern: controller.pattern)
                .frame(width: 34, height: 34)
            VStack(alignment: .leading) {
                Text(block.name).lineLimit(1)
                let uses = controller.pattern.uses(of: block.id)
                Text(uses == 0 ? "Not in the quilt" : uses == 1 ? "Used once" : "Used \(uses) times")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .draggable(LayoutCanvasView.dragPrefix + block.id.uuidString) {
            BlockThumbnail(block: block, pattern: controller.pattern).frame(width: 48, height: 48)
        }
        .contextMenu {
            Button("Edit Block") { controller.edit(block: block.id) }
            Button("Fill Quilt With This Block") { controller.fillQuilt(with: block.id) }
            Button("Duplicate Block") { controller.duplicateBlock(block.id) }
            Divider()
            Button("Delete Block", role: .destructive) { controller.deleteBlock(block.id) }
                .disabled(controller.pattern.blocks.count < 2)
        }
        .help("Drag onto the quilt layout to place it")
    }
}
