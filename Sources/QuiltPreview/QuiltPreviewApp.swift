import SwiftUI

@main
struct QuiltPreviewApp: App {


    var body: some Scene {
        DocumentGroup(newDocument: { QuiltDocument() }) { file in
            EditorView(document: file.document)
        }
        .commands { QuiltCommands() }
    }
}
