import Foundation
import PDFKit
import PencilKit
import UIKit

enum PageSnapshotRenderer {
    /// Renders a single Notebook page (paper background + vector template + PencilKit ink) as a crisp high-resolution UIImage.
    @MainActor
    static func renderNotebookPage(
        document: NoteDocument,
        pageID: UUID,
        store: LibraryStore,
        scale: CGFloat = 2.0
    ) async -> UIImage? {
        store.flushPendingDrawingWrites()
        let drawingURL = store.notebookDrawingURL(documentID: document.id, pageID: pageID)
        let imagesMetadataURL = store.notebookImagesMetadataURL(documentID: document.id, pageID: pageID)
        let imagesDirectoryURL = store.imagesDirectoryURL(for: document.id)
        let style = document.effectiveStyle(forPageID: pageID)
        let pageSize = style.pageSize

        return await Task.detached(priority: .userInitiated) {
            let pageRect = CGRect(origin: .zero, size: pageSize)
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            format.opaque = true

            let renderer = UIGraphicsImageRenderer(size: pageSize, format: format)
            let inkTraits = UITraitCollection(userInterfaceStyle: .light)

            return renderer.image { context in
                PaperTemplateRenderer.draw(
                    in: context.cgContext,
                    rect: pageRect,
                    style: style
                )

                PageImageRenderer.drawAttachments(
                    metadataURL: imagesMetadataURL,
                    imagesDirectoryURL: imagesDirectoryURL,
                    in: context.cgContext,
                    canvasSize: pageSize,
                    targetRect: pageRect
                )

                if let data = try? Data(contentsOf: drawingURL),
                   let rawDrawing = try? PKDrawing(data: data),
                   !rawDrawing.strokes.isEmpty {
                    let drawing = LibraryStore.normalizedCanonicalDrawing(
                        rawDrawing,
                        forPageSize: pageSize,
                        supersampleMultiplier: NiraCanvasScale.multiplier(for: pageSize)
                    )
                    var inkImage: UIImage?
                    inkTraits.performAsCurrent {
                        inkImage = drawing.image(from: pageRect, scale: scale)
                    }
                    inkImage?.draw(in: pageRect)
                }
            }
        }.value
    }

    /// Renders a single PDF page (lossless vector PDFPage + placed images + synchronized PencilKit overlay strokes) as a crisp high-resolution UIImage.
    @MainActor
    static func renderPDFPage(
        document: NoteDocument,
        pageIndex: Int,
        store: LibraryStore,
        scale: CGFloat = 2.0
    ) async -> UIImage? {
        store.flushPendingDrawingWrites()
        guard let sourcePDFURL = store.pdfURL(for: document) else { return nil }
        let pageIDs = store.ensurePDFPageIDs(for: document.id)
        let drawingURL: URL
        let imagesMetadataURL: URL
        if pageIndex >= 0, pageIndex < pageIDs.count {
            let pageID = pageIDs[pageIndex]
            drawingURL = store.pdfAnnotationURL(documentID: document.id, pageID: pageID)
            imagesMetadataURL = store.pdfImagesMetadataURL(documentID: document.id, pageID: pageID)
        } else {
            drawingURL = store.legacyPDFAnnotationURL(documentID: document.id, pageIndex: pageIndex)
            imagesMetadataURL = store.legacyPDFImagesMetadataURL(documentID: document.id, pageIndex: pageIndex)
        }
        let imagesDirectoryURL = store.imagesDirectoryURL(for: document.id)

        return await Task.detached(priority: .userInitiated) {
            guard let pdfDocument = PDFDocument(url: sourcePDFURL),
                  pageIndex >= 0,
                  pageIndex < pdfDocument.pageCount,
                  let page = pdfDocument.page(at: pageIndex) else {
                return nil
            }

            let cropBox = page.bounds(for: .cropBox)
            let normalizedRotation = ((page.rotation % 360) + 360) % 360
            let visualSize: CGSize = (normalizedRotation == 90 || normalizedRotation == 270)
                ? CGSize(width: cropBox.height, height: cropBox.width)
                : CGSize(width: cropBox.width, height: cropBox.height)
            let pageRect = CGRect(origin: .zero, size: visualSize)

            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            format.opaque = true

            let renderer = UIGraphicsImageRenderer(size: visualSize, format: format)
            let lightTraits = UITraitCollection(userInterfaceStyle: .light)

            return renderer.image { context in
                let cgContext = context.cgContext

                cgContext.setFillColor(UIColor.white.cgColor)
                cgContext.fill(pageRect)

                cgContext.saveGState()
                cgContext.translateBy(x: 0, y: pageRect.height)
                cgContext.scaleBy(x: 1.0, y: -1.0)
                page.draw(with: .cropBox, to: cgContext)
                cgContext.restoreGState()

                let canonicalSize = PDFPageGeometry.canonicalCanvasSize(for: page)

                PageImageRenderer.drawAttachments(
                    metadataURL: imagesMetadataURL,
                    imagesDirectoryURL: imagesDirectoryURL,
                    in: cgContext,
                    canvasSize: canonicalSize,
                    targetRect: pageRect
                )

                if let data = try? Data(contentsOf: drawingURL),
                   let rawDrawing = try? PKDrawing(data: data),
                   !rawDrawing.strokes.isEmpty {
                    let drawing = LibraryStore.normalizedCanonicalDrawing(
                        rawDrawing,
                        forPageSize: canonicalSize,
                        supersampleMultiplier: NiraCanvasScale.multiplier(for: canonicalSize)
                    )
                    let canonicalRect = CGRect(origin: .zero, size: canonicalSize)
                    var inkImage: UIImage?
                    lightTraits.performAsCurrent {
                        inkImage = drawing.image(from: canonicalRect, scale: scale)
                    }
                    inkImage?.draw(in: pageRect)
                }
            }
        }.value
    }

    /// Crops a captured viewport UIImage to a user-selected CGRect in view points.
    static func cropViewportImage(_ image: UIImage, rectInView: CGRect, viewSize: CGSize) -> UIImage? {
        guard viewSize.width > 0, viewSize.height > 0,
              rectInView.width > 8, rectInView.height > 8,
              let cgImage = image.cgImage else {
            return nil
        }

        let scaleX = CGFloat(cgImage.width) / viewSize.width
        let scaleY = CGFloat(cgImage.height) / viewSize.height

        let pixelRect = CGRect(
            x: max(0, (rectInView.minX * scaleX).rounded(.down)),
            y: max(0, (rectInView.minY * scaleY).rounded(.down)),
            width: min(CGFloat(cgImage.width), (rectInView.width * scaleX).rounded(.up)),
            height: min(CGFloat(cgImage.height), (rectInView.height * scaleY).rounded(.up))
        ).intersection(CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))

        guard pixelRect.width > 4, pixelRect.height > 4,
              let cropped = cgImage.cropping(to: pixelRect) else {
            return nil
        }

        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }

    /// Captures a live high-resolution snapshot of any UIView (used for pixel-exact region translation).
    @MainActor
    static func captureView(_ view: UIView) -> UIImage? {
        guard view.bounds.width > 0, view.bounds.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = view.window?.screen.scale ?? 2.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(bounds: view.bounds, format: format)
        return renderer.image { _ in
            view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
        }
    }
}
