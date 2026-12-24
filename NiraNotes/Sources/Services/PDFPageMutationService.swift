import CoreGraphics
import Foundation
import PDFKit
import PencilKit
import UIKit

enum PDFPageMutationError: LocalizedError {
    case missingPDFFile
    case unreadablePDF
    case invalidPageIndex
    case cannotDeleteLastPage
    case templateGenerationFailed
    case pageCloneFailed
    case atomicWriteFailed

    var errorDescription: String? {
        switch self {
        case .missingPDFFile:
            return "PDF dosyası bulunamadı."
        case .unreadablePDF:
            return "PDF belgesi okunamadı."
        case .invalidPageIndex:
            return "Geçersiz sayfa konumu."
        case .cannotDeleteLastPage:
            return "PDF belgesindeki son sayfa silinemez."
        case .templateGenerationFailed:
            return "Yeni şablon sayfası oluşturulamadı."
        case .pageCloneFailed:
            return "PDF sayfası çoğaltılamadı."
        case .atomicWriteFailed:
            return "Güncellenmiş PDF dosyası güvenli şekilde kaydedilemedi."
        }
    }
}

/// Off-Main-Thread PDFKit mutation, vector template page creation, atomic disk replacement,
/// and composite thumbnail rendering service.
enum PDFPageMutationService {
    /// Generates a crisp vector `PDFPage` matching `targetVisualSize` (derived from the reference PDF page's
    /// mediaBox & rotation) with the chosen stationery template, paper color, spacing, and line opacity.
    static func makeTemplatePDFPage(
        targetVisualSize: CGSize,
        style: PaperTemplateStyle
    ) -> PDFPage? {
        let safeSize = CGSize(
            width: max(targetVisualSize.width.rounded(), 100),
            height: max(targetVisualSize.height.rounded(), 100)
        )
        let pageRect = CGRect(origin: .zero, size: safeSize)

        // Compute canonical logical size preserving exact aspect ratio so grid/line density matches Notebook pages
        let aspect = safeSize.height / max(safeSize.width, 1)
        let canonicalWidth: CGFloat = safeSize.width >= safeSize.height ? 1024.0 : 792.0
        let canonicalSize = CGSize(
            width: canonicalWidth,
            height: max((canonicalWidth * aspect).rounded(), 100)
        )

        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextCreator as String: "Nira Notes"
        ]

        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)
        let pdfData = renderer.pdfData { context in
            context.beginPage(withBounds: pageRect, pageInfo: [:])
            PaperTemplateRenderer.draw(
                in: context.cgContext,
                rect: pageRect,
                pageSize: canonicalSize,
                color: style.paperColor,
                template: style.paperTemplate,
                spacing: style.clampedSpacing,
                lineOpacity: style.lineOpacity
            )
        }

        guard let tempDoc = PDFDocument(data: pdfData),
              let page = tempDoc.page(at: 0) else {
            return nil
        }
        return page
    }

    /// Creates a fully independent, lossless vector clone of a `PDFPage` (preserving rotation, mediaBox, and cropBox).
    static func clonePDFPage(_ sourcePage: PDFPage) -> PDFPage? {
        let originalRotation = sourcePage.rotation
        if let data = sourcePage.dataRepresentation,
           let singleDoc = PDFDocument(data: data),
           let cloned = singleDoc.page(at: 0) {
            cloned.rotation = originalRotation
            return cloned
        }
        return sourcePage.copy() as? PDFPage
    }

    /// Safely writes `pdfDocument` to a sibling temp file, validates integrity, and atomically replaces `destinationURL`.
    static func writePDFDocumentAtomically(
        _ pdfDocument: PDFDocument,
        to destinationURL: URL
    ) throws {
        let fm = FileManager.default
        let parentDir = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)

        let tempURL = parentDir.appendingPathComponent(".tmp_\(UUID().uuidString).pdf")
        defer {
            if fm.fileExists(atPath: tempURL.path) {
                try? fm.removeItem(at: tempURL)
            }
        }

        let wrote = pdfDocument.write(to: tempURL)
        guard wrote,
              fm.fileExists(atPath: tempURL.path),
              let verificationDoc = PDFDocument(url: tempURL),
              verificationDoc.pageCount == pdfDocument.pageCount else {
            throw PDFPageMutationError.atomicWriteFailed
        }

        if fm.fileExists(atPath: destinationURL.path) {
            _ = try fm.replaceItemAt(
                destinationURL,
                withItemAt: tempURL,
                backupItemName: nil,
                options: [.usingNewMetadataOnly]
            )
        } else {
            try fm.moveItem(at: tempURL, to: destinationURL)
        }
    }

    /// Returns the visual dimensions of a reference PDF page using `.mediaBox` and accounting for `.rotation`.
    static func referenceVisualSize(for page: PDFPage?) -> CGSize {
        guard let page else {
            return CGSize(width: 595, height: 842)
        }
        let mediaBox = page.bounds(for: .mediaBox)
        let normalizedRotation = ((page.rotation % 360) + 360) % 360
        if normalizedRotation == 90 || normalizedRotation == 270 {
            return CGSize(width: max(mediaBox.height, 100), height: max(mediaBox.width, 100))
        }
        return CGSize(width: max(mediaBox.width, 100), height: max(mediaBox.height, 100))
    }

    /// Rotates persisted PencilKit ink & page image metadata 90° clockwise to stay aligned after rotating a PDF page.
    static func rotateAnnotations90CW(
        drawingURL: URL,
        imagesMetadataURL: URL,
        oldCanonicalSize: CGSize,
        newCanonicalSize: CGSize
    ) {
        guard oldCanonicalSize.width > 1, oldCanonicalSize.height > 1,
              newCanonicalSize.width > 1, newCanonicalSize.height > 1 else {
            return
        }

        let scale = newCanonicalSize.width / oldCanonicalSize.height
        let transform = CGAffineTransform(scaleX: scale, y: scale)
            .concatenating(CGAffineTransform(rotationAngle: .pi * 0.5))
            .concatenating(CGAffineTransform(translationX: newCanonicalSize.width, y: 0))

        let fm = FileManager.default

        // 1. Rotate PencilKit strokes
        if fm.fileExists(atPath: drawingURL.path),
           let data = try? Data(contentsOf: drawingURL),
           let rawDrawing = try? PKDrawing(data: data),
           !rawDrawing.strokes.isEmpty {
            let canonical = LibraryStore.normalizedCanonicalDrawing(
                rawDrawing,
                forPageSize: oldCanonicalSize,
                supersampleMultiplier: NiraCanvasScale.multiplier(for: oldCanonicalSize)
            )
            let rotated = canonical.transformed(using: transform)
            try? rotated.dataRepresentation().write(to: drawingURL, options: [.atomic])
        }

        // 2. Rotate placed page image attachments
        if fm.fileExists(atPath: imagesMetadataURL.path) {
            let attachments = LibraryStore.readPageImages(at: imagesMetadataURL)
            if !attachments.isEmpty {
                let updated: [PageImageAttachment] = attachments.map { item in
                    let newCenter = CGPoint(x: item.centerX, y: item.centerY).applying(transform)
                    return PageImageAttachment(
                        id: item.id,
                        fileName: item.fileName,
                        centerX: newCenter.x,
                        centerY: newCenter.y,
                        width: item.width * scale,
                        height: item.height * scale,
                        rotationRadians: item.rotationRadians + (.pi * 0.5),
                        zIndex: item.zIndex
                    )
                }
                if let encoded = try? JSONEncoder().encode(updated) {
                    try? encoded.write(to: imagesMetadataURL, options: [.atomic])
                }
            }
        }
    }

    /// Renders a single PDF page thumbnail with placed images & PencilKit drawings composited on top.
    static func renderCompositePageThumbnail(
        pdfURL: URL,
        pageIndex: Int,
        drawingURL: URL,
        imagesMetadataURL: URL,
        imagesDirectoryURL: URL,
        maxDimension: CGFloat = 340
    ) -> UIImage? {
        guard let pdfDoc = PDFDocument(url: pdfURL),
              pageIndex >= 0,
              pageIndex < pdfDoc.pageCount,
              let page = pdfDoc.page(at: pageIndex) else {
            return nil
        }

        let visualSize = PDFPageGeometry.visualSize(for: page)
        let ratio = maxDimension / max(visualSize.width, visualSize.height, 1)
        let targetSize = CGSize(
            width: max((visualSize.width * ratio).rounded(), 80),
            height: max((visualSize.height * ratio).rounded(), 80)
        )
        let targetRect = CGRect(origin: .zero, size: targetSize)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.5
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)

        return renderer.image { context in
            let cgContext = context.cgContext

            cgContext.setFillColor(UIColor.white.cgColor)
            cgContext.fill(targetRect)

            let scaleX = targetRect.width / max(visualSize.width, 1)
            let scaleY = targetRect.height / max(visualSize.height, 1)
            cgContext.saveGState()
            cgContext.translateBy(x: 0, y: targetRect.height)
            cgContext.scaleBy(x: scaleX, y: -scaleY)
            page.draw(with: .cropBox, to: cgContext)
            cgContext.restoreGState()

            let canonicalSize = PDFPageGeometry.canonicalCanvasSize(for: page)

            PageImageRenderer.drawAttachments(
                metadataURL: imagesMetadataURL,
                imagesDirectoryURL: imagesDirectoryURL,
                in: cgContext,
                canvasSize: canonicalSize,
                targetRect: targetRect
            )

            if FileManager.default.fileExists(atPath: drawingURL.path),
               let data = try? Data(contentsOf: drawingURL),
               let rawDrawing = try? PKDrawing(data: data),
               !rawDrawing.strokes.isEmpty {
                let drawing = LibraryStore.normalizedCanonicalDrawing(
                    rawDrawing,
                    forPageSize: canonicalSize,
                    supersampleMultiplier: NiraCanvasScale.multiplier(for: canonicalSize)
                )
                let sourceRect = CGRect(origin: .zero, size: canonicalSize)
                let inkScale = max((targetRect.width / max(sourceRect.width, 1)) * 2.0, 1.0)
                var inkImage: UIImage?
                lightTraits.performAsCurrent {
                    inkImage = drawing.image(from: sourceRect, scale: inkScale)
                }
                inkImage?.draw(in: targetRect)
            }
        }
    }
}
