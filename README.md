# Quilt Preview

My sister wanted to preview a quilt design with different colors, so I had Claude build an app for her.

## Details

A native macOS app for trying out quilt designs before cutting fabric.

Design one block at a time, then tile the blocks into the quilt.

- **Blocks.** Build each block from 16 basic shapes, draw your own with the Draw tool, or start from 8 traditional blocks. Faint copies around the block show how it repeats.
- **Import a pattern screenshot.** Take one with ⌃⇧⌘4 and paste it (⇧⌘V), drop a picture on the window, or choose a file. Crop it to one block; the app counts the fabrics, finds the pattern's grid and turns every piece into an editable shape fitted to the block.
- **Reshape and cut pieces.** Drag corner handles, double-click an edge to add a corner, Option-click a corner to remove it, or type exact sizes in inches. The Cut tool slices pieces along a line you drag. Cut Out Shape cuts the top selected piece's shape out of the pieces under it; Join Pieces merges pieces that touch.
- **Recolor.** Solids, drawn prints (stripes, dots, gingham, plaid, chevron, crosshatch, floral) or a photo of real fabric.
- **Quilt layout.** Set how many blocks across and down, drag blocks from the sidebar onto squares, turn and flip them, fill with one block or a checkerboard of two, and add sashing and a border. Changing a fabric in the layout's fabric list changes it everywhere.
- Undo works for every change. Save as `.quilt` files and export a PNG of the whole quilt.

## Build

Requires macOS 15 and Xcode.

```bash
scripts/build_app.sh
```

This writes `build/Quilt Preview.app` for running on this Mac.

## Release

```bash
scripts/package_release.sh
```

This writes `build/Quilt-Preview-<version>.dmg` for Apple silicon Macs on macOS 15 or later. It is signed ad hoc, so the first time it's opened macOS blocks it: open System Settings → Privacy & Security, scroll down, click **Open Anyway** next to Quilt Preview, and confirm. After that it opens normally. With an Apple Developer ID the script can sign and notarize instead; see the comments at the top of the script.

## Test

```bash
swift test
```

## Layout

- `Sources/QuiltKit` – model, geometry, photo-to-pieces extraction, drawing. No UI code.
- `Sources/QuiltPreview` – the SwiftUI/AppKit app.

## License

MIT. See [LICENSE](LICENSE).
