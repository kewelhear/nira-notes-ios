import Foundation
import PDFKit
import PencilKit
import UIKit

/// Value-type snapshot of everything needed to render a composite page-1 thumbnail off the Main Thread.
private struct ThumbnailRenderJob: Sendable {
    let documentID: UUID
    let kind: DocumentKind
    let thumbnailURL: URL
    let firstPageStyle: PaperTemplateStyle
    let drawingURL: URL?
    let imagesMetadataURL: URL?
    let imagesDirectoryURL: URL
    let pdfURL: URL?
}

/// Layered live thumbnail generator and cache for both Notebooks and PDFs.
/// Composites paper/PDF background + placed images + PencilKit ink (with supersampled coordinate alignment)
/// onto a crisp `400 × 560 px` (aspect-fitted) JPEG persisted as `thumbnail.jpg` inside each document folder.
@MainActor
final class ThumbnailGenerator {
    static let shared = ThumbnailGenerator()

    private let cache = NSCache<NSString, UIImage>()
    private var generationByDocumentID: [UUID: Int] = [:]

    private init() {
        cache.countLimit = 120
    }

    // MARK: - Cache Helpers

    func cachedThumbnail(for documentID: UUID) -> UIImage? {
        cache.object(forKey: documentID.uuidString as NSString)
    }

    func invalidate(documentID: UUID) {
        cache.removeObject(forKey: documentID.uuidString as NSString)
    }

    // MARK: - Load or Generate (Library Cards)

    /// Returns RAM-cached thumbnail immediately if available, else reads `thumbnail.jpg` from disk,
    /// or lazily renders and persists a fresh composite thumbnail if none exists yet.
    func loadOrGenerateThumbnail(
        for document: NoteDocument,
        store: LibraryStore
    ) async -> UIImage? {
        let key = document.id.uuidString as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let thumbnailURL = store.thumbnailURL(for: document.id)
        let expectedGeneration = generationByDocumentID[document.id] ?? 0

        // Fast path: load existing `thumbnail.jpg` from disk off the Main Thread
        let diskImage: UIImage? = await Task.detached(priority: .utility) {
            guard FileManager.default.fileExists(atPath: thumbnailURL.path),
                  let data = try? Data(contentsOf: thumbnailURL),
                  let image = UIImage(data: data) else {
                return nil
            }
            return image
        }.value

        if let diskImage {
            // Only populate cache if a newer regeneration didn't supersede this load
            if (generationByDocumentID[document.id] ?? 0) == expectedGeneration {
                cache.setObject(diskImage, forKey: key)
            }
            return cache.object(forKey: key) ?? diskImage
        }

        // Fallback: generate & save `thumbnail.jpg` for newly created or legacy documents
        return await regenerateThumbnail(for: document, store: store)
    }

    // MARK: - Regenerate Composite Thumbnail (Background Task)

    /// Renders page 1 (paper/PDF + placed images + PencilKit ink), saves `thumbnail.jpg` atomically,
    /// and refreshes the RAM cache for this document.
    @discardableResult
    func regenerateThumbnail(
        for document: NoteDocument,
        store: LibraryStore
    ) async -> UIImage? {
        let docID = document.id
        let nextGeneration = (generationByDocumentID[docID] ?? 0) + 1
        generationByDocumentID[docID] = nextGeneration

        let job = makeRenderJob(for: document, store: store)

        // Ensure all asynchronous PencilKit / image-metadata disk writes finish before reading
        await store.awaitPendingDrawingWrites()

        let rendered: UIImage? = await Task.detached(priority: .utility) {
            let image = Self.renderCompositeImage(for: job)
            if let image, let jpegData = image.jpegData(compressionQuality: 0.86) {
                let dir = job.thumbnailURL.deletingLastPathComponent()
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try? jpegData.write(to: job.thumbnailURL, options: [.atomic])
            }
            return image
        }.value

        // Apply to RAM cache only if this generation is still the latest
        if generationByDocumentID[docID] == nextGeneration {
            let key = docID.uuidString as NSString
            if let rendered {
                cache.setObject(rendered, forKey: key)
            } else {
                cache.removeObject(forKey: key)
            }
        }

        return rendered
    }

    // MARK: - Job Construction

    private func makeRenderJob(for document: NoteDocument, store: LibraryStore) -> ThumbnailRenderJob {
        let thumbnailURL = store.thumbnailURL(for: document.id)
        let imagesDir = store.imagesDirectoryURL(for: document.id)

        switch document.kind {
        case .notebook:
            let firstPage = document.pages.first
            let style = firstPage.map { document.effectiveStyle(for: $0) } ?? document.defaultPaperStyle
            let drawingURL = firstPage.map { store.notebookDrawingURL(documentID: document.id, pageID: $0.id) }
            let imagesMetaURL = firstPage.map { store.notebookImagesMetadataURL(documentID: document.id, pageID: $0.id) }

            return ThumbnailRenderJob(
                documentID: document.id,
                kind: .notebook,
                thumbnailURL: thumbnailURL,
                firstPageStyle: style,
                drawingURL: drawingURL,
                imagesMetadataURL: imagesMetaURL,
                imagesDirectoryURL: imagesDir,
                pdfURL: nil
            )

        case .pdf:
            let pdfURL = store.pdfURL(for: document)
            let drawingURL: URL
            let imagesMetaURL: URL
            if let firstPageID = document.pdfPageIDs.first {
                drawingURL = store.pdfAnnotationURL(documentID: document.id, pageID: firstPageID)
                imagesMetaURL = store.pdfImagesMetadataURL(documentID: document.id, pageID: firstPageID)
            } else {
                drawingURL = store.legacyPDFAnnotationURL(documentID: document.id, pageIndex: 0)
                imagesMetaURL = store.legacyPDFImagesMetadataURL(documentID: document.id, pageIndex: 0)
            }

            return ThumbnailRenderJob(
                documentID: document.id,
                kind: .pdf,
                thumbnailURL: thumbnailURL,
                firstPageStyle: document.defaultPaperStyle,
                drawingURL: drawingURL,
                imagesMetadataURL: imagesMetaURL,
                imagesDirectoryURL: imagesDir,
                pdfURL: pdfURL
            )
        }
    }

    // MARK: - Off-Main-Thread Layered Composite Renderers

    private nonisolated static func renderCompositeImage(for job: ThumbnailRenderJob) -> UIImage? {
        switch job.kind {
        case .notebook:
            return renderNotebookThumbnail(job: job)
        case .pdf:
            return renderPDFThumbnail(job: job)
        }
    }

    /// Computes crisp pixel dimensions fitting the page's exact aspect ratio inside `400 × 560 px`
    /// (portrait) or `560 × 400 px` (landscape).
    private nonisolated static func thumbnailPixelSize(for sourceSize: CGSize) -> CGSize {
        let safeW = max(sourceSize.width, 1)
        let safeH = max(sourceSize.height, 1)
        let isLandscape = safeW > safeH
        let maxW: CGFloat = isLandscape ? 560 : 400
        let maxH: CGFloat = isLandscape ? 400 : 560

        let ratio = min(maxW / safeW, maxH / safeH)
        return CGSize(
            width: max((safeW * ratio).rounded(), 120),
            height: max((safeH * ratio).rounded(), 120)
        )
    }

    /// Resolves the exact source coordinate rect for `PKDrawing.image(from:scale:)`, accounting for
    /// both canonical `1x` drawings and supersampled `pageSize * canvasScaleMultiplier` drawings
    /// so handwriting never shifts or clips on thumbnails.
    private nonisolated static func drawingSourceRect(
        for drawing: PKDrawing,
        canonicalPageSize: CGSize
    ) -> CGRect {
        let b = drawing.bounds
        let mult = NiraCanvasScale.multiplier(for: canonicalPageSize)
        if canonicalPageSize.width > 10,
           canonicalPageSize.height > 10,
           mult > 1.01,
           (b.maxX > canonicalPageSize.width * 1.45 || b.maxY > canonicalPageSize.height * 1.45) {
            return CGRect(
                origin: .zero,
                size: CGSize(
                    width: canonicalPageSize.width * mult,
                    height: canonicalPageSize.height * mult
                )
            )
        }
        return CGRect(origin: .zero, size: canonicalPageSize)
    }

    private nonisolated static func renderNotebookThumbnail(job: ThumbnailRenderJob) -> UIImage? {
        let pageSize = job.firstPageStyle.pageSize
        let targetSize = thumbnailPixelSize(for: pageSize)
        let targetRect = CGRect(origin: .zero, size: targetSize)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)

        return renderer.image { context in
            let cgContext = context.cgContext

            // 1. Paper background color + active template (lined, grid, dot, Cornell, isometric, etc.)
            let scaleX = targetRect.width / max(pageSize.width, 1)
            let scaleY = targetRect.height / max(pageSize.height, 1)
            cgContext.saveGState()
            cgContext.scaleBy(x: scaleX, y: scaleY)
            PaperTemplateRenderer.draw(
                in: cgContext,
                rect: CGRect(origin: .zero, size: pageSize),
                style: job.firstPageStyle
            )
            cgContext.restoreGState()

            // 2. Placed & scanned images on page 1
            if let imagesMetadataURL = job.imagesMetadataURL {
                PageImageRenderer.drawAttachments(
                    metadataURL: imagesMetadataURL,
                    imagesDirectoryURL: job.imagesDirectoryURL,
                    in: cgContext,
                    canvasSize: pageSize,
                    targetRect: targetRect
                )
            }

            // 3. PencilKit handwriting on page 1 mapped accurately into targetRect
            if let drawingURL = job.drawingURL,
               FileManager.default.fileExists(atPath: drawingURL.path),
               let data = try? Data(contentsOf: drawingURL),
               let drawing = try? PKDrawing(data: data),
               !drawing.strokes.isEmpty {
                let sourceRect = drawingSourceRect(for: drawing, canonicalPageSize: pageSize)
                let inkScale = max((targetRect.width / max(sourceRect.width, 1)) * 2.0, 1.0)
                var inkImage: UIImage?
                lightTraits.performAsCurrent {
                    inkImage = drawing.image(from: sourceRect, scale: inkScale)
                }
                inkImage?.draw(in: targetRect)
            }
        }
    }

    private nonisolated static func renderPDFThumbnail(job: ThumbnailRenderJob) -> UIImage? {
        guard let pdfURL = job.pdfURL,
              let pdfDocument = PDFDocument(url: pdfURL),
              let firstPage = pdfDocument.page(at: 0) else {
            return nil
        }

        let cropBox = firstPage.bounds(for: .cropBox)
        let normalizedRotation = ((firstPage.rotation % 360) + 360) % 360
        let visualSize: CGSize = (normalizedRotation == 90 || normalizedRotation == 270)
            ? CGSize(width: cropBox.height, height: cropBox.width)
            : CGSize(width: cropBox.width, height: cropBox.height)

        let targetSize = thumbnailPixelSize(for: visualSize)
        let targetRect = CGRect(origin: .zero, size: targetSize)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)

        return renderer.image { context in
            let cgContext = context.cgContext

            // 1. White PDF background + vector page 1
            cgContext.setFillColor(UIColor.white.cgColor)
            cgContext.fill(targetRect)

            let scaleX = targetRect.width / max(visualSize.width, 1)
            let scaleY = targetRect.height / max(visualSize.height, 1)
            cgContext.saveGState()
            cgContext.translateBy(x: 0, y: targetRect.height)
            cgContext.scaleBy(x: scaleX, y: -scaleY)
            firstPage.draw(with: .cropBox, to: cgContext)
            cgContext.restoreGState()

            let canonicalSize = PDFPageGeometry.canonicalCanvasSize(for: firstPage)

            // 2. Placed & scanned images on PDF page 1
            if let imagesMetadataURL = job.imagesMetadataURL {
                PageImageRenderer.drawAttachments(
                    metadataURL: imagesMetadataURL,
                    imagesDirectoryURL: job.imagesDirectoryURL,
                    in: cgContext,
                    canvasSize: canonicalSize,
                    targetRect: targetRect
                )
            }

            // 3. PencilKit annotations & highlights on PDF page 1 mapped 1:1 into targetRect
            if let drawingURL = job.drawingURL,
               FileManager.default.fileExists(atPath: drawingURL.path),
               let data = try? Data(contentsOf: drawingURL),
               let drawing = try? PKDrawing(data: data),
               !drawing.strokes.isEmpty {
                let sourceRect = drawingSourceRect(for: drawing, canonicalPageSize: canonicalSize)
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
