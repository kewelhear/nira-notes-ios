import Foundation
import PDFKit
import PencilKit
import UIKit

enum PDFExportError: LocalizedError {
    case missingSourcePDF
    case unreadableSourcePDF
    case emptyDocument

    var errorDescription: String? {
        switch self {
        case .missingSourcePDF:
            return "Kaynak PDF dosyası yerel depolamada bulunamadı."
        case .unreadableSourcePDF:
            return "Kaynak PDF belgesi okunamadı."
        case .emptyDocument:
            return "Dışa aktarılacak sayfa bulunamadı."
        }
    }
}

enum PDFExporter {
    /// Exports a Notebook or annotated PDF document to a high-resolution, lossless temporary `.pdf` file.
    @MainActor
    static func export(document: NoteDocument, store: LibraryStore) async throws -> URL {
        store.flushPendingDrawingWrites()
        let outputURL = makeExportFileURL(for: document.title)

        switch document.kind {
        case .notebook:
            guard !document.pages.isEmpty else {
                throw PDFExportError.emptyDocument
            }

            let pageItems: [(drawingURL: URL, imagesMetadataURL: URL, style: PaperTemplateStyle)] = document.pages.map { page in
                (
                    drawingURL: store.notebookDrawingURL(documentID: document.id, pageID: page.id),
                    imagesMetadataURL: store.notebookImagesMetadataURL(documentID: document.id, pageID: page.id),
                    style: document.effectiveStyle(for: page)
                )
            }
            let imagesDir = store.imagesDirectoryURL(for: document.id)
            let title = document.title

            try await Task.detached(priority: .userInitiated) {
                try renderNotebookPDF(
                    title: title,
                    pageItems: pageItems,
                    imagesDirectoryURL: imagesDir,
                    outputURL: outputURL
                )
            }.value

            return outputURL

        case .pdf:
            guard let sourcePDFURL = store.pdfURL(for: document),
                  FileManager.default.fileExists(atPath: sourcePDFURL.path) else {
                throw PDFExportError.missingSourcePDF
            }

            let title = document.title
            let documentID = document.id
            let pageIDs = store.ensurePDFPageIDs(for: documentID)
            let pageAssetURLs: [(drawingURL: URL, imagesMetadataURL: URL)] = pageIDs.map { pageID in
                (
                    drawingURL: store.pdfAnnotationURL(documentID: documentID, pageID: pageID),
                    imagesMetadataURL: store.pdfImagesMetadataURL(documentID: documentID, pageID: pageID)
                )
            }
            let annotationsDir = store.directoryURL(for: documentID)
                .appendingPathComponent("annotations", isDirectory: true)
            let imagesDir = store.imagesDirectoryURL(for: documentID)

            try await Task.detached(priority: .userInitiated) {
                try renderAnnotatedPDF(
                    title: title,
                    sourcePDFURL: sourcePDFURL,
                    pageAssetURLs: pageAssetURLs,
                    annotationsDirectoryURL: annotationsDir,
                    imagesDirectoryURL: imagesDir,
                    outputURL: outputURL
                )
            }.value

            return outputURL
        }
    }

    // MARK: - Notebook PDF Rendering

    private static func renderNotebookPDF(
        title: String,
        pageItems: [(drawingURL: URL, imagesMetadataURL: URL, style: PaperTemplateStyle)],
        imagesDirectoryURL: URL,
        outputURL: URL
    ) throws {
        let firstSize = pageItems.first?.style.pageSize ?? PageSizePreset.a4.size(for: .portrait)
        let format = makeRendererFormat(title: title)
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: firstSize), format: format)
        let inkTraits = UITraitCollection(userInterfaceStyle: .light)

        try renderer.writePDF(to: outputURL) { context in
            for item in pageItems {
                autoreleasepool {
                    let style = item.style
                    let pageSize = style.pageSize
                    let pageBounds = CGRect(origin: .zero, size: pageSize)
                    context.beginPage(withBounds: pageBounds, pageInfo: [:])

                    // 1. Vector paper background + customizable template drawn directly into PDF CGContext
                    PaperTemplateRenderer.draw(
                        in: context.cgContext,
                        rect: pageBounds,
                        style: style
                    )

                    // 2. Placed & scanned page images (below PencilKit ink so annotations stay visible on top)
                    PageImageRenderer.drawAttachments(
                        metadataURL: item.imagesMetadataURL,
                        imagesDirectoryURL: imagesDirectoryURL,
                        in: context.cgContext,
                        canvasSize: pageSize,
                        targetRect: pageBounds
                    )

                    // 3. High-resolution PencilKit ink strokes matching paper light appearance
                    if let data = try? Data(contentsOf: item.drawingURL),
                       let rawDrawing = try? PKDrawing(data: data),
                       !rawDrawing.strokes.isEmpty {
                        let drawing = LibraryStore.normalizedCanonicalDrawing(
                            rawDrawing,
                            forPageSize: pageSize,
                            supersampleMultiplier: NiraCanvasScale.multiplier(for: pageSize)
                        )
                        var inkImage: UIImage?
                        inkTraits.performAsCurrent {
                            inkImage = drawing.image(from: pageBounds, scale: 3.0)
                        }
                        inkImage?.draw(in: pageBounds)
                    }
                }
            }
        }
    }

    // MARK: - Annotated PDF Rendering

    private static func renderAnnotatedPDF(
        title: String,
        sourcePDFURL: URL,
        pageAssetURLs: [(drawingURL: URL, imagesMetadataURL: URL)],
        annotationsDirectoryURL: URL,
        imagesDirectoryURL: URL,
        outputURL: URL
    ) throws {
        guard let pdfDocument = PDFDocument(url: sourcePDFURL) else {
            throw PDFExportError.unreadableSourcePDF
        }
        guard pdfDocument.pageCount > 0 else {
            throw PDFExportError.emptyDocument
        }

        let firstBounds = visualPageRect(for: pdfDocument.page(at: 0))
        let format = makeRendererFormat(title: title)
        let renderer = UIGraphicsPDFRenderer(bounds: firstBounds, format: format)
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)

        try renderer.writePDF(to: outputURL) { context in
            for pageIndex in 0..<pdfDocument.pageCount {
                autoreleasepool {
                    guard let page = pdfDocument.page(at: pageIndex) else { return }

                    // Preserve exact visual size and orientation (including rotated/mixed-size pages)
                    let pageRect = visualPageRect(for: page)
                    context.beginPage(withBounds: pageRect, pageInfo: [:])

                    let cgContext = context.cgContext

                    // White page base
                    cgContext.saveGState()
                    cgContext.setFillColor(UIColor.white.cgColor)
                    cgContext.fill(pageRect)
                    cgContext.restoreGState()

                    // 1. Draw original PDF page vector content losslessly (preserving rotation & cropBox)
                    cgContext.saveGState()
                    cgContext.translateBy(x: 0, y: pageRect.height)
                    cgContext.scaleBy(x: 1.0, y: -1.0)
                    page.draw(with: .cropBox, to: cgContext)
                    cgContext.restoreGState()

                    let canonicalSize = PDFPageGeometry.canonicalCanvasSize(for: page)

                    // 2. Placed & scanned images mapped 1:1 from canonical canvas size onto the PDF page
                    let imagesMetadataURL = pageIndex < pageAssetURLs.count
                        ? pageAssetURLs[pageIndex].imagesMetadataURL
                        : annotationsDirectoryURL.appendingPathComponent("page_\(pageIndex).images.json")
                    PageImageRenderer.drawAttachments(
                        metadataURL: imagesMetadataURL,
                        imagesDirectoryURL: imagesDirectoryURL,
                        in: cgContext,
                        canvasSize: canonicalSize,
                        targetRect: pageRect
                    )

                    // 3. Overlay PencilKit annotation strokes mapped 1:1 from canonical canvas size onto the PDF page
                    let drawingURL = pageIndex < pageAssetURLs.count
                        ? pageAssetURLs[pageIndex].drawingURL
                        : annotationsDirectoryURL.appendingPathComponent("page_\(pageIndex).drawing")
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
                            inkImage = drawing.image(from: canonicalRect, scale: 3.0)
                        }
                        inkImage?.draw(in: pageRect)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private static func visualPageRect(for page: PDFPage?) -> CGRect {
        guard let page else {
            return CGRect(origin: .zero, size: PageOrientation.portrait.pageSize)
        }
        let cropBox = page.bounds(for: .cropBox)
        let normalizedRotation = ((page.rotation % 360) + 360) % 360
        let visualSize: CGSize
        if normalizedRotation == 90 || normalizedRotation == 270 {
            visualSize = CGSize(width: cropBox.height, height: cropBox.width)
        } else {
            visualSize = CGSize(width: cropBox.width, height: cropBox.height)
        }
        return CGRect(origin: .zero, size: visualSize)
    }

    private static func makeRendererFormat(title: String) -> UIGraphicsPDFRendererFormat {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: title,
            kCGPDFContextCreator as String: "Nira Notes",
            kCGPDFContextAuthor as String: "Nira Notes"
        ]
        return format
    }

    private static func makeExportFileURL(for rawTitle: String) -> URL {
        let exportsDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NiraExports", isDirectory: true)
        try? FileManager.default.createDirectory(at: exportsDir, withIntermediateDirectories: true)

        let invalidCharacters = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = rawTitle
            .components(separatedBy: invalidCharacters)
            .joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fileName = (cleaned.isEmpty ? "Nira_Notes" : cleaned) + ".pdf"
        let targetURL = exportsDir.appendingPathComponent(fileName)

        if FileManager.default.fileExists(atPath: targetURL.path) {
            try? FileManager.default.removeItem(at: targetURL)
        }
        return targetURL
    }
}
