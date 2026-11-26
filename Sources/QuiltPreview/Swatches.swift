import QuiltKit
import SwiftUI

@MainActor
enum SwatchRenderer {
    static let shared = QuiltRenderer()
}

/// A square of fabric, showing about four inches of the print.
struct FabricSwatch: View {
    let fabric: Fabric
    let images: [String: Data]
    var inches: Double = 4

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                let unit = size.width / inches
                cg.scaleBy(x: unit, y: unit)
                let rect = CGRect(x: 0, y: 0, width: size.width / unit, height: size.height / unit)
                cg.clip(to: rect)
                SwatchRenderer.shared.fill(fabric, rect: rect, anchor: CGPoint(x: rect.midX, y: rect.midY), images: images, in: cg)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.separator))
    }
}

struct ShapeIcon: View {
    let kind: ShapeKind

    var body: some View {
        Canvas { context, size in
            let pts = kind.points(size: 1, center: .zero)
            let b = Geometry.bounds(pts)
            let s = min(size.width, size.height) * 0.9 / max(b.width, b.height)
            var path = Path()
            path.addLines(pts.map { CGPoint(x: size.width / 2 + $0.x * s, y: size.height / 2 + $0.y * s) })
            path.closeSubpath()
            context.fill(path, with: .color(.accentColor.opacity(0.35)))
            context.stroke(path, with: .color(.accentColor), lineWidth: 1.2)
        }
    }
}

struct BlockPreview: View {
    let kind: BlockKind

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                let pieces = kind.pieces(origin: .zero, size: size.width)
                for piece in pieces {
                    SwatchRenderer.shared.draw(piece, images: [:], in: cg)
                }
                SwatchRenderer.shared.strokeSeams(of: pieces, color: RGBA(0, 0, 0, 0.35), width: 0.5, in: cg)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

/// A small picture of a block, for the sidebar and menus.
struct BlockThumbnail: View {
    let block: Block
    let pattern: QuiltPattern

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                let unit = min(size.width, size.height) / pattern.blockSize
                cg.scaleBy(x: unit, y: unit)
                cg.setFillColor(pattern.background.cgColor)
                cg.fill(pattern.blockRect)
                cg.clip(to: pattern.blockRect)
                for piece in block.pieces {
                    SwatchRenderer.shared.draw(piece, images: pattern.images, in: cg)
                }
                SwatchRenderer.shared.strokeSeams(of: block.pieces, color: RGBA(0, 0, 0, 0.3), width: 0.5 / unit, in: cg)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.separator))
    }
}
