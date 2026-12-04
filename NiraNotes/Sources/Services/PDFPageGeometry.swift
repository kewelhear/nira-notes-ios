import CoreGraphics
import PDFKit

/// Shared deterministic PDF page geometry helper ensuring 1:1 stroke alignment across
/// the live `PKCanvasView` editor, lossless `PDFExporter`, and `PageSnapshotRenderer`.
enum PDFPageGeometry {
    /// Returns the visually oriented page size in PDF points (accounting for `page.rotation` and `.cropBox`).
    static func visualSize(for page: PDFPage) -> CGSize {
        let cropBox = page.bounds(for: .cropBox)
        let normalizedRotation = ((page.rotation % 360) + 360) % 360
        if normalizedRotation == 90 || normalizedRotation == 270 {
            return CGSize(width: max(cropBox.height, 1), height: max(cropBox.width, 1))
        }
        return CGSize(width: max(cropBox.width, 1), height: max(cropBox.height, 1))
    }

    /// Returns a deterministic standard-width logical canvas size preserving the PDF page's exact aspect ratio.
    /// Keeps pen widths (`1.5`, `2.0`, etc.) naturally fine, crisp, and identical to Notebook pages regardless of
    /// whether the underlying PDF has small or oversized point dimensions.
    static func canonicalCanvasSize(for page: PDFPage) -> CGSize {
        let visual = visualSize(for: page)
        let aspect = visual.height / max(visual.width, 1)
        let targetWidth: CGFloat = visual.width >= visual.height ? 1024.0 : 792.0
        return CGSize(
            width: targetWidth,
            height: max((targetWidth * aspect).rounded(), 100)
        )
    }
}
