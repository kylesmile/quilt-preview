import QuiltKit
import SwiftUI

/// Shows the pieces found in a photo and lets the user tune the search before accepting.
struct ImportSheet: View {
    let item: ImportItem
    let onFinish: (ExtractionResult, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var options = ExtractionOptions()
    @State private var detail = 0.5
    @State private var result: ExtractionResult?
    @State private var working = false
    @State private var view = PreviewMode.outlines

    enum PreviewMode: String, CaseIterable, Identifiable {
        case outlines = "Outlines on Photo"
        case pieces = "Pieces"
        var id: String { rawValue }
    }

    private let renderer = QuiltRenderer()

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 10) {
                Picker("Preview", selection: $view) {
                    ForEach(PreviewMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 320)
                preview
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(16)

            Divider()

            VStack(alignment: .leading, spacing: 0) {
                Form {
                    Section("Picture") {
                        Picker("Kind", selection: $options.kind) {
                            ForEach(PictureKind.allCases) { Text($0.displayName).tag($0) }
                        }
                        Toggle("Ignore outlines between pieces", isOn: $options.removeOutlines)
                    }
                    Section("Finding Pieces") {
                        Stepper("Fabrics: \(options.colorCount)", value: $options.colorCount, in: 2...16)
                        LabeledContent("Detail") {
                            Slider(value: $detail, in: 0...1) {
                                Text("Detail")
                            } minimumValueLabel: {
                                Text("Less")
                            } maximumValueLabel: {
                                Text("More")
                            }
                        }
                        LabeledContent("Edges") {
                            Slider(value: $options.smoothing, in: 0.5...4) {
                                Text("Edges")
                            } minimumValueLabel: {
                                Text("Exact")
                            } maximumValueLabel: {
                                Text("Straight")
                            }
                        }
                    }
                    Section("Size") {
                        LabeledContent("Quilt width") {
                            HStack(spacing: 4) {
                                TextField("Width", value: $options.quiltWidth, format: .number.precision(.fractionLength(0...2)))
                                    .labelsHidden()
                                    .multilineTextAlignment(.trailing)
                                    .frame(maxWidth: 70)
                                Text("in").foregroundStyle(.secondary)
                            }
                        }
                        if let result {
                            LabeledContent("Quilt height", value: String(format: "%.1f in", result.size.height))
                        }
                    }
                    Section {
                        HStack {
                            if working { ProgressView().controlSize(.small) }
                            Text(summary).foregroundStyle(.secondary)
                        }
                        Text("Tip: if two fabrics merge, add a fabric. If one fabric splits into many pieces, lower the detail.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)

                HStack {
                    Button("Cancel", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Add to Quilt") { finish(replace: false) }
                        .disabled(result == nil)
                    Button("Replace Quilt") { finish(replace: true) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(result == nil)
                }
                .padding(16)
            }
            .frame(width: 340)
        }
        .frame(minWidth: 960, minHeight: 640)
        .onChange(of: detail) { _, t in
            options.minPieceFraction = 0.02 * pow(0.005, t)
        }
        .task(id: options) { await extract() }
    }

    private var summary: String {
        guard let result else { return "Looking for pieces…" }
        return result.pieces.count == 1 ? "Found 1 piece" : "Found \(result.pieces.count) pieces"
    }

    private var preview: some View {
        Canvas { context, size in
            let iw = CGFloat(item.image.width)
            let ih = CGFloat(item.image.height)
            let s = min(size.width / iw, size.height / ih)
            let rect = CGRect(x: (size.width - iw * s) / 2, y: (size.height - ih * s) / 2, width: iw * s, height: ih * s)
            if view == .outlines {
                context.draw(Image(decorative: item.image, scale: 1), in: rect)
            }
            guard let result, result.size.width > 0 else { return }
            let unit = rect.width / result.size.width
            context.withCGContext { cg in
                cg.translateBy(x: rect.minX, y: rect.minY)
                cg.scaleBy(x: unit, y: unit)
                if view == .pieces {
                    cg.setFillColor(CGColor(gray: 1, alpha: 1))
                    cg.fill(CGRect(origin: .zero, size: result.size))
                    for piece in result.pieces {
                        renderer.draw(piece, images: [:], in: cg)
                    }
                    renderer.strokeSeams(of: result.pieces, color: RGBA(0.2, 0.2, 0.2, 0.7), width: 1 / unit, in: cg)
                } else {
                    renderer.strokeSeams(of: result.pieces, color: RGBA(0, 0, 0, 0.6), width: 3.5 / unit, in: cg)
                    renderer.strokeSeams(of: result.pieces, color: RGBA(1, 0.85, 0.1), width: 1.5 / unit, in: cg)
                }
            }
        }
    }

    private func extract() async {
        working = true
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return }
        let image = item.image
        let opts = options
        let found = await Task.detached(priority: .userInitiated) {
            PieceExtractor.extract(from: image, options: opts)
        }.value
        guard !Task.isCancelled else { return }
        result = found
        working = false
    }

    private func finish(replace: Bool) {
        guard let result else { return }
        onFinish(result, replace)
        dismiss()
    }
}
