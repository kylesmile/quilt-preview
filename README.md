# Quilt Preview

A native macOS app for trying out quilt designs before cutting fabric.

- **Import a photo** of a quilt or a pattern drawing. The app finds each piece, shows them over the photo, and lets you tune how many fabrics to look for, how much detail to keep, and how straight edges should be.
- **Recolor any piece**: solid colors, drawn prints (stripes, dots, gingham, plaid, chevron, crosshatch, floral), or a photo of real fabric. Click a fabric in the sidebar to select every piece cut from it and change them all at once.
- **Reshape pieces**: drag corner handles, double-click an edge to add a corner, Option-click a corner to remove it. Set exact sizes in inches.
- **Build from scratch** with 16 basic shapes, 8 traditional blocks, or the Draw tool (click corner by corner). Duplicate, repeat in a grid, rotate, flip.
- Pieces snap to each other's corners and to the grid (hold ⌘ to drag freely). Undo works for every change. Save as `.quilt` files, export a PNG.

## Build

Requires macOS 15 and Xcode.

```bash
scripts/build_app.sh
```

This writes `build/Quilt Preview.app`. Copy it to `/Applications` or send it to someone else. It is signed ad hoc, so the first launch on another Mac needs right-click → Open.

## Test

```bash
swift test
```

## Layout

- `Sources/QuiltKit` – model, geometry, photo-to-pieces extraction, drawing. No UI code.
- `Sources/QuiltPreview` – the SwiftUI/AppKit app.
