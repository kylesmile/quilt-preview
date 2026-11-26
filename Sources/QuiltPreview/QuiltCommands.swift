import SwiftUI

struct QuiltCommands: Commands {
    @FocusedObject private var controller: EditorController?

    private var noSelection: Bool { !(controller?.hasSelection ?? false) }

    var body: some Commands {
        CommandGroup(after: .importExport) {
            Button("Import Pattern Picture…") { controller?.choosePattern() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(controller == nil)
            Button("Import Screenshot from Clipboard") { controller?.importFromClipboard() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(controller == nil)
            Button("Export Picture…") { controller?.exportPicture() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(controller == nil)
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Duplicate") { controller?.duplicateSelection() }
                .keyboardShortcut("d")
                .disabled(noSelection)
        }

        CommandMenu("Piece") {
            Button("Rotate Right") { controller?.rotateSelection(by: 90) }
                .keyboardShortcut("r")
                .disabled(noSelection)
            Button("Rotate Left") { controller?.rotateSelection(by: -90) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(noSelection)
            Button("Flip Left to Right") { controller?.flipSelection(horizontally: true) }
                .disabled(noSelection)
            Button("Flip Top to Bottom") { controller?.flipSelection(horizontally: false) }
                .disabled(noSelection)
            Button(noSelection ? "Snap Block to Grid" : "Snap Pieces to Grid") { controller?.snapCornersToGrid() }
                .keyboardShortcut("g", modifiers: [.command, .option])
                .disabled(controller?.currentBlockID == nil)
            Divider()
            Button("Cut Out Shape") { controller?.cutOutSelection() }
                .keyboardShortcut("x", modifiers: [.command, .option])
                .disabled(noSelection)
            Button("Join Pieces") { controller?.joinSelection() }
                .keyboardShortcut("j")
                .disabled((controller?.selection.count ?? 0) < 2)
            Divider()
            Button("Repeat in a Grid…") { controller?.showingRepeat = true }
                .disabled(noSelection)
            Divider()
            Button("Bring to Front") { controller?.bringSelectionToFront() }
                .keyboardShortcut("]", modifiers: [.command, .shift])
                .disabled(noSelection)
            Button("Send to Back") { controller?.sendSelectionToBack() }
                .keyboardShortcut("[", modifiers: [.command, .shift])
                .disabled(noSelection)
        }

        CommandMenu("Quilt") {
            Button("Quilt Layout") { controller?.mode = .layout }
                .keyboardShortcut("l")
                .disabled(controller == nil)
            Button("New Block") { controller?.newBlock() }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(controller == nil)
            Button("Duplicate Block") { if let id = controller?.currentBlockID { controller?.duplicateBlock(id) } }
                .disabled(controller?.currentBlockID == nil)
            Button("Fill Quilt With This Block") { if let id = controller?.currentBlockID { controller?.fillQuilt(with: id) } }
                .disabled(controller?.currentBlockID == nil)
            Divider()
            Button("Delete Block") { if let id = controller?.currentBlockID { controller?.deleteBlock(id) } }
                .disabled(controller?.currentBlockID == nil || (controller?.pattern.blocks.count ?? 0) < 2)
        }

        CommandGroup(after: .toolbar) {
            Button("Zoom In") { controller?.canvasCommands.send(.zoomIn) }
                .keyboardShortcut("=")
            Button("Zoom Out") { controller?.canvasCommands.send(.zoomOut) }
                .keyboardShortcut("-")
            Button("Zoom to Fit") { controller?.canvasCommands.send(.fit) }
                .keyboardShortcut("0")
            Divider()
        }
    }
}
