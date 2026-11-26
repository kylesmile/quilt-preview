import QuiltKit
import SwiftUI

struct LibrarySidebar: View {
    @ObservedObject var controller: EditorController
    private let columns = [GridItem(.adaptive(minimum: 60), spacing: 4)]

    var body: some View {
        List {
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
                        .help("Add a \(kind.displayName.lowercased())")
                    }
                }
            }

            Section("Blocks") {
                ForEach(BlockKind.allCases) { kind in
                    Button { controller.addBlock(kind) } label: {
                        HStack {
                            BlockPreview(kind: kind).frame(width: 28, height: 28)
                            Text(kind.displayName)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Add a 12 inch \(kind.displayName) block")
                }
            }

            Section("Fabrics in This Quilt") {
                let palette = controller.pattern.palette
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
                                .frame(width: 28, height: 28)
                            VStack(alignment: .leading) {
                                Text(entry.fabric.style.displayName)
                                Text(entry.pieceIDs.count == 1 ? "1 piece" : "\(entry.pieceIDs.count) pieces")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.sidebar)
    }
}
