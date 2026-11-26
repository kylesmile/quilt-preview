import CoreGraphics
import Foundation

public enum PictureKind: String, CaseIterable, Identifiable, Sendable {
    /// A screenshot or digital drawing of a pattern: flat colors, crisp edges, maybe outlines.
    case screenshot
    /// A photo of a real quilt or a printed page. Smooths out noise and fabric texture.
    case photo

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .screenshot: "Screenshot or drawing"
        case .photo: "Photo of a real quilt"
        }
    }
}

/// How to use the pattern grid to cut apart same-colored pieces that touch.
public enum GridSplitting: String, CaseIterable, Identifiable, Sendable {
    /// Leave every area whole.
    case off
    /// Cut only areas that clearly hold several pieces (concave or wrapped around others).
    case mergedAreas
    /// Cut every area into grid squares. Best for patterns made of one-square pieces.
    case everySquare

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: "Don't split"
        case .mergedAreas: "Where shapes run together"
        case .everySquare: "Every grid square"
        }
    }
}

/// The square grid most quilt patterns are laid out on.
public struct PatternGrid: Equatable, Sendable {
    public var columns: Int
    public var rows: Int

    public init(columns: Int, rows: Int) {
        self.columns = columns
        self.rows = rows
    }
}

public struct ExtractionOptions: Equatable, Sendable {
    public var kind: PictureKind = .screenshot
    /// How many distinct fabrics to look for. `nil` counts them automatically.
    public var colorCount: Int?
    /// Regions smaller than this share of the picture merge into their neighbours.
    public var minPieceFraction: Double = 0.0015
    /// How far (in working pixels) an outline may stray to become a straight edge.
    public var smoothing: Double = 1.5
    /// Width of the finished quilt in inches.
    public var quiltWidth: Double = 60
    /// Treat thin regions (outlines between pieces) as seams, not pieces.
    public var removeOutlines: Bool = true
    /// Cut areas where same-colored pieces run together along the pattern grid.
    public var gridSplitting: GridSplitting = .mergedAreas
    /// The pattern grid. `nil` finds it automatically.
    public var grid: PatternGrid?
    /// Overrides the working resolution. Mostly for tests.
    public var maxDimension: Int?

    public init() {}

    var workingDimension: Int { maxDimension ?? (kind == .photo ? 480 : 900) }
    var reducesNoise: Bool { kind == .photo }
}

public struct ExtractionResult: Sendable {
    public var pieces: [Piece]
    /// Quilt size in inches; the picture maps onto (0, 0, width, height).
    public var size: CGSize
    /// How many fabrics were looked for.
    public var colorCount: Int
    /// The grid used to split same-colored areas, if any.
    public var grid: PatternGrid?
}

/// Turns a picture of a quilt pattern into editable pieces.
///
/// Steps: shrink the picture, group its colors (k-means in Lab space), find connected regions,
/// fold specks and outlines into their neighbours, cut areas where same-colored pieces touch
/// along the pattern grid, trace each region's edge, straighten it, then weld nearby corners
/// so neighbouring pieces meet.
public enum PieceExtractor {
    public static func extract(from image: CGImage, options: ExtractionOptions = ExtractionOptions()) -> ExtractionResult {
        var raster = Raster(image: image, maxDimension: options.workingDimension)
        if options.reducesNoise { raster.boxBlur() }
        let w = raster.width
        let h = raster.height

        let k = options.colorCount ?? suggestedColorCount(raster.pixels, width: w, height: h, kind: options.kind)
        let clusters = kMeans(raster.pixels.map(lab), k: max(1, k))
        var labels = clusters.labels
        if options.reducesNoise {
            labels = modeFilter(labels, width: w, height: h, classes: clusters.count)
            labels = modeFilter(labels, width: w, height: h, classes: clusters.count)
        }
        let colors = meanColors(raster.pixels, labels: labels, classes: clusters.count)
        let colorLabels = labels
        // Thin lines (outlines, blended edge pixels) get a color of their own that is never kept,
        // so they still separate the pieces on either side, then those pieces grow over them.
        let lineLabel = clusters.count
        if options.removeOutlines {
            let solid = solidPixels(labels, width: w, height: h, radius: 1)
            for i in labels.indices where !solid[i] { labels[i] = lineLabel }
        }

        let minArea = max(4, Int(options.minPieceFraction * Double(w * h)))
        var regions = labelRegions(labels, width: w, height: h)
        var keep = prune(&regions, minArea: minArea, dropLabel: lineLabel, width: w, height: h)

        var usedGrid: PatternGrid?
        if options.gridSplitting != .off, let lines = gridLines(colorLabels, width: w, height: h, grid: options.grid) {
            usedGrid = PatternGrid(columns: lines.xs.count + 1, rows: lines.ys.count + 1)
            let merged = options.gridSplitting == .everySquare
                ? keep
                : mergedRegions(regions, keep: keep, width: w, height: h)
            if merged.contains(true) {
                regions = split(regions, merged: merged, lines: lines, width: w, height: h)
                keep = prune(&regions, minArea: minArea, dropLabel: lineLabel, width: w, height: h)
            }
        }

        let starts = firstPixels(regions, width: w, height: h)
        var polygons: [[CGPoint]] = []
        var polygonLabels: [Int] = []
        for c in 0..<regions.count where keep[c] && starts[c] >= 0 {
            let s = starts[c]
            let outline = traceOutline(regions.ids, width: w, height: h, id: Int32(c), startX: s % w, startY: s / w)
            let simple = Geometry.simplifyClosed(outline, tolerance: options.smoothing)
            if simple.count >= 3 {
                polygons.append(simple)
                polygonLabels.append(regions.labels[c])
            }
        }
        weld(&polygons, tolerance: max(1.0, options.smoothing * 1.2))
        // Welding can leave small jogs beside shared corners; straighten once more.
        let minEdge = max(4, options.smoothing * 3)
        polygons = polygons.map {
            Geometry.simplifyClosed(Geometry.removeShortEdges($0, minLength: minEdge), tolerance: options.smoothing)
        }

        let unit = options.quiltWidth / Double(w)
        var pieces: [Piece] = []
        for (i, polygon) in polygons.enumerated() where polygon.count >= 3 {
            let points = polygon.map {
                CGPoint(x: (Double($0.x) * unit * 1000).rounded() / 1000, y: (Double($0.y) * unit * 1000).rounded() / 1000)
            }
            guard Geometry.area(points) > 0 else { continue }
            pieces.append(Piece(points: points, fabric: .solid(colors[polygonLabels[i]])))
        }
        // Big pieces first, so pieces enclosed by others draw on top.
        pieces.sort { $0.area > $1.area }
        return ExtractionResult(
            pieces: pieces,
            size: CGSize(width: options.quiltWidth, height: Double(h) * unit),
            colorCount: clusters.count,
            grid: usedGrid
        )
    }

    /// The part of a screenshot that holds the pattern, without plain margins around it.
    /// In image pixels, top-left origin.
    public static func contentBounds(of image: CGImage) -> CGRect {
        let full = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let raster = Raster(image: image, maxDimension: 400)
        let w = raster.width
        let h = raster.height
        guard w > 4, h > 4 else { return full }

        var border: [SIMD3<Float>] = []
        for x in 0..<w {
            border.append(raster.pixels[x])
            border.append(raster.pixels[(h - 1) * w + x])
        }
        for y in 0..<h {
            border.append(raster.pixels[y * w])
            border.append(raster.pixels[y * w + w - 1])
        }
        var counts: [Int: Int] = [:]
        for p in border { counts[bin(p), default: 0] += 1 }
        guard let (top, n) = counts.max(by: { $0.value < $1.value }), Double(n) > Double(border.count) * 0.6 else {
            return full
        }
        let margin = border.filter { bin($0) == top }
        let background = margin.reduce(SIMD3<Float>(repeating: 0), +) / Float(margin.count)

        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w {
                let d = raster.pixels[y * w + x] - background
                if abs(d.x) + abs(d.y) + abs(d.z) > 0.12 {
                    minX = min(minX, x)
                    maxX = max(maxX, x)
                    minY = min(minY, y)
                    maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return full }
        let sx = Double(image.width) / Double(w)
        let sy = Double(image.height) / Double(h)
        let rect = CGRect(
            x: (Double(minX) * sx).rounded(.down), y: (Double(minY) * sy).rounded(.down),
            width: (Double(maxX - minX + 1) * sx).rounded(.up), height: (Double(maxY - minY + 1) * sy).rounded(.up)
        ).intersection(full)
        return rect.width * rect.height > full.width * full.height * 0.97 ? full : rect
    }

    // MARK: Fabric count

    /// Counts the flat colors in a screenshot: colors covering a real share of the picture,
    /// ignoring the blended pixels along edges. Photos get a fixed guess.
    static func suggestedColorCount(_ pixels: [SIMD3<Float>], width w: Int, height h: Int, kind: PictureKind) -> Int {
        guard kind == .screenshot, !pixels.isEmpty else { return 6 }
        let bins = pixels.map(bin)
        var counts = [Int](repeating: 0, count: 4096)
        // Only pixels inside flat areas count, so blended edges and thin lines don't.
        for y in 0..<h {
            for x in 0..<w {
                let b = bins[y * w + x]
                if x > 0, bins[y * w + x - 1] != b { continue }
                if x < w - 1, bins[y * w + x + 1] != b { continue }
                if y > 0, bins[(y - 1) * w + x] != b { continue }
                if y < h - 1, bins[(y + 1) * w + x] != b { continue }
                counts[b] += 1
            }
        }
        let threshold = max(1, pixels.count * 3 / 1000)
        let common = counts.indices.filter { counts[$0] >= threshold }.sorted { counts[$0] > counts[$1] }
        var kept: [Int] = []
        for b in common where !kept.contains(where: { binDistance($0, b) <= 1 }) {
            kept.append(b)
        }
        return min(16, max(2, kept.count))
    }

    /// A 4-bit-per-channel color bin.
    static func bin(_ p: SIMD3<Float>) -> Int {
        let r = min(15, max(0, Int(p.x * 16)))
        let g = min(15, max(0, Int(p.y * 16)))
        let b = min(15, max(0, Int(p.z * 16)))
        return r << 8 | g << 4 | b
    }

    static func binDistance(_ a: Int, _ b: Int) -> Int {
        max(abs((a >> 8) - (b >> 8)), abs(((a >> 4) & 15) - ((b >> 4) & 15)), abs((a & 15) - (b & 15)))
    }

    // MARK: Pattern grid

    /// Interior cut positions: a cut at x lies between pixel columns x-1 and x.
    struct GridLines {
        var xs: [Int]
        var ys: [Int]
    }

    /// Finds the pattern grid from where colors change, or places the requested one,
    /// nudging each line onto the nearest strong edge.
    static func gridLines(_ labels: [Int], width w: Int, height h: Int, grid: PatternGrid?) -> GridLines? {
        var vertical = [Int](repeating: 0, count: w)
        var horizontal = [Int](repeating: 0, count: h)
        for y in 0..<h {
            for x in 0..<w {
                let l = labels[y * w + x]
                if x > 0, labels[y * w + x - 1] != l { vertical[x] += 1 }
                if y > 0, labels[(y - 1) * w + x] != l { horizontal[y] += 1 }
            }
        }
        let columns = grid?.columns ?? detectCount(vertical, crossLength: h)
        let rows = grid?.rows ?? detectCount(horizontal, crossLength: w)
        let xs = cuts(count: columns, profile: vertical)
        let ys = cuts(count: rows, profile: horizontal)
        return xs.isEmpty && ys.isEmpty ? nil : GridLines(xs: xs, ys: ys)
    }

    /// The coarsest even split of the picture that has a line at (nearly) every long straight edge.
    /// Lines may cross plain areas, since neighbouring blocks often share a background.
    static func detectCount(_ profile: [Int], crossLength: Int) -> Int {
        let length = profile.count
        let strong = Double(crossLength) * 0.15
        var edges: [Double] = []
        var x = 3
        while x < length - 3 {
            if Double(profile[x]) >= strong {
                var end = x
                while end + 1 < length - 3, Double(profile[end + 1]) >= strong { end += 1 }
                edges.append(Double(x + end) / 2)
                x = end + 1
            } else {
                x += 1
            }
        }
        guard !edges.isEmpty else { return 1 }
        for n in 2...48 {
            let p = Double(length) / Double(n)
            guard p >= 6 else { break }
            let explained = edges.filter { e in
                let k = (e / p).rounded()
                return k >= 1 && k < Double(n) && abs(e - k * p) <= 2.5
            }
            if Double(explained.count) >= 0.9 * Double(edges.count) { return n }
        }
        return 1
    }

    static func cuts(count n: Int, profile: [Int]) -> [Int] {
        let length = profile.count
        guard n > 1, length > 2 else { return [] }
        let p = Double(length) / Double(n)
        return (1..<n).map { k in
            let c = Int((Double(k) * p).rounded())
            let window = max(1, c - 3)...min(length - 1, c + 3)
            return window.max { profile[$0] < profile[$1] } ?? c
        }
    }

    /// Regions that cover much less than their outline's convex hull: areas where several
    /// same-colored pieces touch, or where a background surrounds other pieces.
    static func mergedRegions(_ regions: Regions, keep: [Bool], width w: Int, height h: Int) -> [Bool] {
        let starts = firstPixels(regions, width: w, height: h)
        var areas = [Int](repeating: 0, count: regions.count)
        for id in regions.ids { areas[Int(id)] += 1 }
        return (0..<regions.count).map { c in
            guard keep[c], starts[c] >= 0 else { return false }
            let outline = traceOutline(regions.ids, width: w, height: h, id: Int32(c), startX: starts[c] % w, startY: starts[c] / w)
            let hull = Geometry.area(Geometry.convexHull(outline))
            return hull > 0 && Double(areas[c]) < hull * 0.88
        }
    }

    /// Cuts merged regions along the grid lines; other regions stay whole.
    static func split(_ regions: Regions, merged: [Bool], lines: GridLines, width w: Int, height h: Int) -> Regions {
        var column = [Int](repeating: 0, count: w)
        var row = [Int](repeating: 0, count: h)
        for x in 0..<w { column[x] = lines.xs.filter { $0 <= x }.count }
        for y in 0..<h { row[y] = lines.ys.filter { $0 <= y }.count }
        let stride = lines.xs.count + 2
        var keys = [Int](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let old = Int(regions.ids[y * w + x])
                let cell = merged[old] ? row[y] * stride + column[x] + 1 : 0
                keys[y * w + x] = old << 20 | cell
            }
        }
        var result = labelRegions(keys, width: w, height: h)
        result.labels = result.labels.map { regions.labels[$0 >> 20] }
        return result
    }

    /// Marks specks for removal, then grows the remaining regions over them.
    static func prune(_ regions: inout Regions, minArea: Int, dropLabel: Int, width w: Int, height h: Int) -> [Bool] {
        var areas = [Int](repeating: 0, count: regions.count)
        for id in regions.ids { areas[Int(id)] += 1 }
        var keep = [Bool](repeating: true, count: regions.count)
        for c in 0..<regions.count where areas[c] < minArea || regions.labels[c] == dropLabel {
            keep[c] = false
        }
        if !keep.contains(true), let largest = areas.indices.max(by: { areas[$0] < areas[$1] }) {
            keep[largest] = true
        }
        absorb(&regions.ids, keep: keep, width: w, height: h)
        return keep
    }

    static func firstPixels(_ regions: Regions, width w: Int, height h: Int) -> [Int] {
        var starts = [Int](repeating: -1, count: regions.count)
        for i in 0..<(w * h) {
            let c = Int(regions.ids[i])
            if starts[c] < 0 { starts[c] = i }
        }
        return starts
    }

    // MARK: Pixels

    struct Raster {
        let width: Int
        let height: Int
        var pixels: [SIMD3<Float>]

        init(image: CGImage, maxDimension: Int) {
            let longest = max(image.width, image.height)
            let scale = longest > maxDimension ? Double(maxDimension) / Double(longest) : 1
            let w = max(1, Int((Double(image.width) * scale).rounded()))
            let h = max(1, Int((Double(image.height) * scale).rounded()))
            var bytes = [UInt8](repeating: 255, count: w * h * 4)
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            bytes.withUnsafeMutableBytes { buffer in
                guard let ctx = CGContext(
                    data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return }
                ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
                ctx.interpolationQuality = .high
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
            width = w
            height = h
            pixels = (0..<(w * h)).map { i in
                SIMD3<Float>(Float(bytes[i * 4]), Float(bytes[i * 4 + 1]), Float(bytes[i * 4 + 2])) / 255
            }
        }

        mutating func boxBlur() {
            var out = pixels
            for y in 0..<height {
                for x in 0..<width {
                    var sum = SIMD3<Float>(repeating: 0)
                    var n: Float = 0
                    for dy in -1...1 {
                        let yy = y + dy
                        guard yy >= 0, yy < height else { continue }
                        for dx in -1...1 {
                            let xx = x + dx
                            guard xx >= 0, xx < width else { continue }
                            sum += pixels[yy * width + xx]
                            n += 1
                        }
                    }
                    out[y * width + x] = sum / n
                }
            }
            pixels = out
        }
    }

    static func lab(_ c: SIMD3<Float>) -> SIMD3<Float> {
        func linear(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func f(_ t: Float) -> Float { t > 0.008856 ? cbrt(t) : 7.787 * t + 16 / 116 }
        let r = linear(c.x), g = linear(c.y), b = linear(c.z)
        let x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
        let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883
        return SIMD3(116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z)))
    }

    // MARK: Color groups

    struct Clusters {
        var labels: [Int]
        var count: Int
    }

    static func kMeans(_ points: [SIMD3<Float>], k: Int, iterations: Int = 15) -> Clusters {
        guard !points.isEmpty else { return Clusters(labels: [], count: 1) }
        var rng = SplitMix64(seed: 0x5EED)
        let sample: [SIMD3<Float>] = points.count <= 20_000
            ? points
            : (0..<20_000).map { _ in points[Int(rng.next() % UInt64(points.count))] }

        // k-means++ seeding.
        var centers = [sample[Int(rng.next() % UInt64(sample.count))]]
        var nearest = sample.map { distanceSquared($0, centers[0]) }
        while centers.count < k {
            let total = nearest.reduce(0, +)
            guard total > 1e-6 else { break }
            var target = Float(Double(rng.next() % 1_000_000) / 1_000_000) * total
            var pick = sample.count - 1
            for i in nearest.indices {
                target -= nearest[i]
                if target <= 0 {
                    pick = i
                    break
                }
            }
            centers.append(sample[pick])
            for i in sample.indices {
                nearest[i] = min(nearest[i], distanceSquared(sample[i], sample[pick]))
            }
        }

        for _ in 0..<iterations {
            var sums = [SIMD3<Float>](repeating: .zero, count: centers.count)
            var counts = [Int](repeating: 0, count: centers.count)
            for p in sample {
                let j = closest(p, centers)
                sums[j] += p
                counts[j] += 1
            }
            for j in centers.indices where counts[j] > 0 {
                centers[j] = sums[j] / Float(counts[j])
            }
        }
        return Clusters(labels: points.map { closest($0, centers) }, count: centers.count)
    }

    static func modeFilter(_ labels: [Int], width w: Int, height h: Int, classes: Int) -> [Int] {
        var out = labels
        var counts = [Int](repeating: 0, count: classes)
        for y in 0..<h {
            for x in 0..<w {
                for k in 0..<classes { counts[k] = 0 }
                for dy in -1...1 {
                    let yy = y + dy
                    guard yy >= 0, yy < h else { continue }
                    for dx in -1...1 {
                        let xx = x + dx
                        guard xx >= 0, xx < w else { continue }
                        counts[labels[yy * w + xx]] += 1
                    }
                }
                let current = labels[y * w + x]
                var best = current
                for k in 0..<classes where counts[k] > counts[best] { best = k }
                out[y * w + x] = best
            }
        }
        return out
    }

    static func meanColors(_ pixels: [SIMD3<Float>], labels: [Int], classes: Int) -> [RGBA] {
        var sums = [SIMD3<Double>](repeating: .zero, count: classes)
        var counts = [Int](repeating: 0, count: classes)
        for i in labels.indices {
            let p = pixels[i]
            sums[labels[i]] += SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z))
            counts[labels[i]] += 1
        }
        return (0..<classes).map { j in
            guard counts[j] > 0 else { return .white }
            let m = sums[j] / Double(counts[j])
            return RGBA((m.x * 255).rounded() / 255, (m.y * 255).rounded() / 255, (m.z * 255).rounded() / 255)
        }
    }

    // MARK: Regions

    struct Regions {
        var ids: [Int32]
        var areas: [Int]
        var labels: [Int]
        var count: Int { areas.count }
    }

    /// 4-connected regions of equal label.
    static func labelRegions(_ labels: [Int], width w: Int, height h: Int) -> Regions {
        var ids = [Int32](repeating: -1, count: w * h)
        var areas: [Int] = []
        var regionLabels: [Int] = []
        var stack: [Int] = []
        for start in 0..<(w * h) where ids[start] < 0 {
            let id = Int32(areas.count)
            let label = labels[start]
            ids[start] = id
            stack.append(start)
            var area = 0
            while let i = stack.popLast() {
                area += 1
                let x = i % w
                let y = i / w
                if x > 0, ids[i - 1] < 0, labels[i - 1] == label { ids[i - 1] = id; stack.append(i - 1) }
                if x < w - 1, ids[i + 1] < 0, labels[i + 1] == label { ids[i + 1] = id; stack.append(i + 1) }
                if y > 0, ids[i - w] < 0, labels[i - w] == label { ids[i - w] = id; stack.append(i - w) }
                if y < h - 1, ids[i + w] < 0, labels[i + w] == label { ids[i + w] = id; stack.append(i + w) }
            }
            areas.append(area)
            regionLabels.append(label)
        }
        return Regions(ids: ids, areas: areas, labels: regionLabels)
    }

    /// Pixels that lie in a patch of their own color at least `2 * radius + 1` pixels across.
    /// The rest are lines, slivers and blended edges.
    static func solidPixels(_ labels: [Int], width w: Int, height h: Int, radius r: Int) -> [Bool] {
        let n = w * h
        var core = [Bool](repeating: false, count: n)
        for y in 0..<h {
            for x in 0..<w {
                let l = labels[y * w + x]
                var all = true
                scan: for dy in -r...r {
                    let yy = y + dy
                    guard yy >= 0, yy < h else { continue }
                    for dx in -r...r {
                        let xx = x + dx
                        guard xx >= 0, xx < w else { continue }
                        if labels[yy * w + xx] != l {
                            all = false
                            break scan
                        }
                    }
                }
                core[y * w + x] = all
            }
        }
        var solid = [Bool](repeating: false, count: n)
        for y in 0..<h {
            for x in 0..<w {
                let l = labels[y * w + x]
                scan: for dy in -r...r {
                    let yy = y + dy
                    guard yy >= 0, yy < h else { continue }
                    for dx in -r...r {
                        let xx = x + dx
                        guard xx >= 0, xx < w else { continue }
                        if core[yy * w + xx], labels[yy * w + xx] == l {
                            solid[y * w + x] = true
                            break scan
                        }
                    }
                }
            }
        }
        return solid
    }

    /// Grows kept regions into the pixels of dropped ones, evenly from every side.
    static func absorb(_ ids: inout [Int32], keep: [Bool], width w: Int, height h: Int) {
        let n = w * h
        var open = [Bool](repeating: false, count: n)
        for i in 0..<n where !keep[Int(ids[i])] { open[i] = true }
        var queue: [Int] = []
        for i in 0..<n where !open[i] {
            let x = i % w
            if (x > 0 && open[i - 1]) || (x < w - 1 && open[i + 1]) || (i >= w && open[i - w]) || (i + w < n && open[i + w]) {
                queue.append(i)
            }
        }
        var head = 0
        while head < queue.count {
            let i = queue[head]
            head += 1
            let id = ids[i]
            let x = i % w
            for j in [x > 0 ? i - 1 : -1, x < w - 1 ? i + 1 : -1, i - w, i + w] where j >= 0 && j < n && open[j] {
                open[j] = false
                ids[j] = id
                queue.append(j)
            }
        }
    }

    // MARK: Outlines

    /// Walks the outer edge of a region along pixel corners, keeping the region on the right.
    /// Returns only the corners where the edge turns.
    static func traceOutline(_ ids: [Int32], width w: Int, height h: Int, id: Int32, startX: Int, startY: Int) -> [CGPoint] {
        func inside(_ x: Int, _ y: Int) -> Bool {
            x >= 0 && y >= 0 && x < w && y < h && ids[y * w + x] == id
        }
        let dx = [1, 0, -1, 0]
        let dy = [0, 1, 0, -1]
        var x = startX
        var y = startY
        var dir = 0
        var points = [CGPoint(x: x, y: y)]
        let limit = 4 * (w + 1) * (h + 1)
        var steps = 0
        repeat {
            x += dx[dir]
            y += dy[dir]
            // Pixels ahead-left and ahead-right of the corner we just reached.
            let (left, right): (Bool, Bool) = switch dir {
            case 0: (inside(x, y - 1), inside(x, y))
            case 1: (inside(x, y), inside(x - 1, y))
            case 2: (inside(x - 1, y), inside(x - 1, y - 1))
            default: (inside(x - 1, y - 1), inside(x, y - 1))
            }
            let next = !right ? (dir + 1) % 4 : left ? (dir + 3) % 4 : dir
            if next != dir { points.append(CGPoint(x: x, y: y)) }
            dir = next
            steps += 1
        } while !(x == startX && y == startY && dir == 0) && steps < limit
        if points.count > 1, points.last == points.first { points.removeLast() }
        return points
    }

    /// Merges corners from different pieces that sit within `tolerance` of each other.
    static func weld(_ polygons: inout [[CGPoint]], tolerance: Double) {
        struct Cell: Hashable {
            let x: Int
            let y: Int
        }
        var anchors: [CGPoint] = []
        var sums: [SIMD2<Double>] = []
        var counts: [Int] = []
        var grid: [Cell: [Int]] = [:]
        var assignment: [[Int]] = []
        for polygon in polygons {
            var indices: [Int] = []
            for p in polygon {
                let cx = Int(floor(Double(p.x) / tolerance))
                let cy = Int(floor(Double(p.y) / tolerance))
                var found = -1
                var best = tolerance
                for ox in -1...1 {
                    for oy in -1...1 {
                        for a in grid[Cell(x: cx + ox, y: cy + oy)] ?? [] {
                            let d = Geometry.distance(anchors[a], p)
                            if d <= best {
                                best = d
                                found = a
                            }
                        }
                    }
                }
                if found < 0 {
                    found = anchors.count
                    anchors.append(p)
                    sums.append(.zero)
                    counts.append(0)
                    grid[Cell(x: cx, y: cy), default: []].append(found)
                }
                sums[found] += SIMD2(Double(p.x), Double(p.y))
                counts[found] += 1
                indices.append(found)
            }
            assignment.append(indices)
        }
        let positions = sums.indices.map { CGPoint(x: sums[$0].x / Double(counts[$0]), y: sums[$0].y / Double(counts[$0])) }
        for k in polygons.indices {
            var out: [Int] = []
            for a in assignment[k] where out.last != a { out.append(a) }
            while out.count > 1, out.first == out.last { out.removeLast() }
            polygons[k] = out.map { positions[$0] }
        }
    }

    // MARK: Helpers

    private static func distanceSquared(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        let d = a - b
        return (d * d).sum()
    }

    private static func closest(_ p: SIMD3<Float>, _ centers: [SIMD3<Float>]) -> Int {
        var best = 0
        var bestD = Float.infinity
        for j in centers.indices {
            let d = distanceSquared(p, centers[j])
            if d < bestD {
                bestD = d
                best = j
            }
        }
        return best
    }
}

/// Small, seedable random source so extraction gives the same result every time.
struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
