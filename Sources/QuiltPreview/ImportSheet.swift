import QuiltKit
import SwiftUI

/// Shows the pieces found in a pattern screenshot and lets the user crop it to one block and
/// tune the search before accepting.
struct ImportSheet: View {
    let item: ImportItem
    let blockSize: Double
    /// The block being traced into, or `nil` for a new block.
    let blockName: String?
    let onFinish: (ExtractionResult, Data, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var options = ExtractionOptions()
    @State private var crop: CGRect
    @State private var cropDraft: CGRect?
    @State private var detail = 0.5
    @State private var result: ExtractionResult?
    @State private var working = false
    @State private var view = PreviewMode.outlines

    enum PreviewMode: String, CaseIterable, Identifiable {
        case outlines = "Outlines on Picture"
        case pieces = "Pieces"
        var id: String { rawValue }
    }

    private struct Request: Equatable {
        var options: ExtractionOptions
        var crop: CGRect
    }

    private let renderer = QuiltRenderer()

    init(item: ImportItem, blockSize: Double, blockName: String?, onFinish: @escaping (ExtractionResult, Data, Bool) -> Void) {
        self.item = item
        self.blockSize = blockSize
        self.blockName = blockName
        self.onFinish = onFinish
        _crop = State(initialValue: PieceExtractor.contentBounds(of: item.image))
    }

    private var fullRect: CGRect { CGRect(x: 0, y: 0, width: item.image.width, height: item.image.height) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 10) {
                Picker("Preview", selection: $view) {
                    ForEach(PreviewMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 320)
                GeometryReader { geo in
                    preview(in: geo.size)
                        .gesture(cropGesture(in: geo.size))
                }
                Text("Drag across the picture to crop it to one block.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            VStack(alignment: .leading, spacing: 0) {
                Form {
                    Section("Picture") {
                        Picker("Kind", selection: $options.kind) {
                            ForEach(PictureKind.allCases) { Text($0.displayName).tag($0) }
                        }
                        HStack {
                            Button("Trim Margins") { crop = PieceExtractor.contentBounds(of: item.image) }
                            Button("Use Whole Picture") { crop = fullRect }
                                .disabled(crop == fullRect)
                        }
                    }
                    Section("Finding Pieces") {
                        fabricsRow
                        Toggle("Ignore outlines between pieces", isOn: $options.removeOutlines)
                        Picker("Split along grid", selection: $options.gridSplitting) {
                            ForEach(GridSplitting.allCases) { Text($0.displayName).tag($0) }
                        }
                        if options.gridSplitting != .off { gridRows }
                        Toggle(isOn: $options.alignCorners) {
                            VStack(alignment: .leading) {
                                Text("Line up corners")
                                if options.alignCorners {
                                    Text(result?.cornerDivisions.map { "On a grid of \($0) × \($0)" } ?? "No even grid found")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .help("Move corners onto the even grid the pattern is drawn on, so pieces meet exactly")
                        LabeledContent("Detail") {
                            Slider(value: $detail, in: 0...1) {
                                Text("Detail")
                            } minimumValueLabel: {
                                Text("Less")
                            } maximumValueLabel: {
                                Text("More")
                            }
                            .labelsHidden()
                        }
                        LabeledContent("Edges") {
                            Slider(value: $options.smoothing, in: 0.5...4) {
                                Text("Edges")
                            } minimumValueLabel: {
                                Text("Exact")
                            } maximumValueLabel: {
                                Text("Straight")
                            }
                            .labelsHidden()
                        }
                    }
                    Section("Size") {
                        Text("The cropped picture is fitted to your \(String(format: "%g", blockSize)) inch block.")
                            .foregroundStyle(.secondary)
                    }
                    Section {
                        HStack {
                            if working { ProgressView().controlSize(.small) }
                            Text(summary).foregroundStyle(.secondary)
                        }
                        Text("If two fabrics come out as one, add a fabric. If one piece breaks into many, lower the detail. If background pieces run together, check the grid matches the pattern's squares.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)

                HStack {
                    Button("Cancel", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    if let blockName {
                        Button("Add to \(blockName)") { finish(replace: false) }
                            .disabled(result == nil)
                        Button("Replace \(blockName)") { finish(replace: true) }
                            .keyboardShortcut(.defaultAction)
                            .disabled(result == nil)
                    } else {
                        Button("Make New Block") { finish(replace: true) }
                            .keyboardShortcut(.defaultAction)
                            .disabled(result == nil)
                    }
                }
                .padding(16)
            }
            .frame(width: 360)
        }
        .frame(minWidth: 1000, minHeight: 680)
        .onChange(of: detail) { _, t in
            options.minPieceFraction = 0.02 * pow(0.005, t)
        }
        .task(id: Request(options: options, crop: crop)) { await extract() }
    }

    // MARK: Controls

    @ViewBuilder
    private var fabricsRow: some View {
        if let count = options.colorCount {
            LabeledContent("Fabrics") {
                HStack {
                    Stepper("\(count)", value: Binding(get: { count }, set: { options.colorCount = $0 }), in: 2...16)
                    Button("Auto") { options.colorCount = nil }
                }
            }
        } else {
            LabeledContent("Fabrics") {
                HStack {
                    Text(result.map { "\($0.colorCount), counted" } ?? "Counting…").foregroundStyle(.secondary)
                    Button("Change") { options.colorCount = result?.colorCount ?? 6 }
                }
            }
        }
    }

    @ViewBuilder
    private var gridRows: some View {
        let found = result?.grid
        if let grid = options.grid {
            LabeledContent("Grid") {
                HStack {
                    Stepper("\(grid.columns) across", value: Binding(
                        get: { grid.columns }, set: { options.grid?.columns = $0 }
                    ), in: 1...48)
                    Stepper("\(grid.rows) down", value: Binding(
                        get: { grid.rows }, set: { options.grid?.rows = $0 }
                    ), in: 1...48)
                }
            }
            Button("Find Grid Automatically") { options.grid = nil }
        } else {
            LabeledContent("Grid") {
                HStack {
                    Text(found.map { "\($0.columns) × \($0.rows), found" } ?? "None found").foregroundStyle(.secondary)
                    Button("Change") { options.grid = found ?? PatternGrid(columns: 4, rows: 4) }
                }
            }
        }
    }

    private var summary: String {
        guard let result else { return "Looking for pieces…" }
        return result.pieces.count == 1 ? "Found 1 piece" : "Found \(result.pieces.count) pieces"
    }

    // MARK: Preview

    /// Where the whole picture sits in the preview, and its scale.
    private func layout(in size: CGSize) -> (rect: CGRect, scale: CGFloat) {
        let iw = CGFloat(item.image.width)
        let ih = CGFloat(item.image.height)
        let s = min(size.width / iw, size.height / ih)
        return (CGRect(x: (size.width - iw * s) / 2, y: (size.height - ih * s) / 2, width: iw * s, height: ih * s), s)
    }

    private func toPreview(_ r: CGRect, in size: CGSize) -> CGRect {
        let (rect, s) = layout(in: size)
        return CGRect(x: rect.minX + r.minX * s, y: rect.minY + r.minY * s, width: r.width * s, height: r.height * s)
    }

    private func preview(in size: CGSize) -> some View {
        Canvas { context, _ in
            let (rect, _) = layout(in: size)
            let cropRect = toPreview(cropDraft ?? crop, in: size)
            if view == .outlines {
                context.draw(Image(decorative: item.image, scale: 1), in: rect)
                var shade = Path(rect)
                shade.addRect(cropRect)
                context.fill(shade, with: .color(.black.opacity(0.5)), style: FillStyle(eoFill: true))
            }
            context.stroke(Path(cropRect), with: .color(.accentColor), lineWidth: 1.5)
            guard cropDraft == nil, let result, result.size.width > 0 else { return }

            let unit = cropRect.width / result.size.width
            context.withCGContext { cg in
                cg.translateBy(x: cropRect.minX, y: cropRect.minY)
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
            if let grid = result.grid, options.gridSplitting != .off {
                var lines = Path()
                for c in 1..<max(grid.columns, 1) {
                    let x = cropRect.minX + cropRect.width * CGFloat(c) / CGFloat(grid.columns)
                    lines.move(to: CGPoint(x: x, y: cropRect.minY))
                    lines.addLine(to: CGPoint(x: x, y: cropRect.maxY))
                }
                for r in 1..<max(grid.rows, 1) {
                    let y = cropRect.minY + cropRect.height * CGFloat(r) / CGFloat(grid.rows)
                    lines.move(to: CGPoint(x: cropRect.minX, y: y))
                    lines.addLine(to: CGPoint(x: cropRect.maxX, y: y))
                }
                context.stroke(lines, with: .color(.cyan.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
    }

    private func cropGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { drag in
                let (rect, s) = layout(in: size)
                func image(_ p: CGPoint) -> CGPoint {
                    CGPoint(x: min(max((p.x - rect.minX) / s, 0), fullRect.width),
                            y: min(max((p.y - rect.minY) / s, 0), fullRect.height))
                }
                let a = image(drag.startLocation)
                let b = image(drag.location)
                cropDraft = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).integral
            }
            .onEnded { _ in
                if let draft = cropDraft, draft.width >= 20, draft.height >= 20 {
                    crop = draft
                }
                cropDraft = nil
            }
    }

    // MARK: Work

    private var croppedImage: CGImage {
        crop == fullRect ? item.image : (item.image.cropping(to: crop) ?? item.image)
    }

    private func extract() async {
        working = true
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return }
        let image = croppedImage
        var opts = options
        // Fit the longer side of the crop to the block.
        opts.quiltWidth = blockSize * Double(crop.width) / Double(max(crop.width, crop.height, 1))
        let found = await Task.detached(priority: .userInitiated) {
            PieceExtractor.extract(from: image, options: opts)
        }.value
        guard !Task.isCancelled else { return }
        result = found
        working = false
    }

    private func finish(replace: Bool) {
        guard let result else { return }
        let data = crop == fullRect ? item.data : (ImageLoader.encode(croppedImage, as: .png) ?? item.data)
        onFinish(result, data, replace)
        dismiss()
    }
}
