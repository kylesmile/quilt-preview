import SwiftUI

@main
struct QuiltPreviewApp: App {
    init() {
        // Open a new quilt at launch instead of the Open panel. Opening files, recent files
        // and new documents stay in the File menu (⌘O, Open Recent, ⌘N).
        UserDefaults.standard.register(defaults: ["NSShowAppCentricOpenPanelInsteadOfUntitledFile": false])
    }

    var body: some Scene {
        DocumentGroup(newDocument: { QuiltDocument() }) { file in
            EditorView(document: file.document)
        }
        .commands { QuiltCommands() }
    }
}
