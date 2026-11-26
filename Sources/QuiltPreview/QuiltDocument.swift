import QuiltKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let quiltPattern = UTType(exportedAs: "com.quiltpreview.quilt", conformingTo: .json)
}

final class QuiltDocument: ReferenceFileDocument {
    static var readableContentTypes: [UTType] { [.quiltPattern] }

    @Published var pattern: QuiltPattern

    init(pattern: QuiltPattern = QuiltPattern()) {
        self.pattern = pattern
    }

    required init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        pattern = try QuiltFile.decode(data)
    }

    func snapshot(contentType: UTType) throws -> QuiltPattern {
        pattern.prunedImages()
    }

    func fileWrapper(snapshot: QuiltPattern, configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try QuiltFile.encode(snapshot))
    }
}
