import Foundation
import Observation
import PDFKit
import PencilKit
import UIKit

@MainActor
@Observable
final class LibraryStore {
    var folders: [NoteFolder] = []
    var documents: [NoteDocument] = []
    var itemOrder: [String] = []
    var errorMessage: String?

    var pencilOnlyMode: Bool {
        didSet {
            UserDefaults.standard.set(pencilOnlyMode, forKey: Self.pencilOnlyKey)
        }
    }

    private static let pencilOnlyKey = "com.kewelhear.niranotes.pencilOnlyMode"

    private let fileManager: FileManager
    private let rootDirectoryURL: URL
    private let documentsStorageURL: URL
    private let indexFileURL: URL

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    @ObservationIgnored
    private var pendingThumbnailTasks: [UUID: Task<Void, Never>] = [:]

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.pencilOnlyMode = UserDefaults.standard.bool(forKey: Self.pencilOnlyKey)

        let baseDocs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.rootDirectoryURL = baseDocs.appendingPathComponent("NiraNotes", isDirectory: true)
        self.documentsStorageURL = rootDirectoryURL.appendingPathComponent("Documents", isDirectory: true)
        self.indexFileURL = rootDirectoryURL.appendingPathComponent("nira_library_index.json")

        let jsonEncoder = JSONEncoder()
        jsonEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        jsonEncoder.dateEncodingStrategy = .iso8601
        self.encoder = jsonEncoder

        let jsonDecoder = JSONDecoder()
        jsonDecoder.dateDecodingStrategy = .iso8601
        self.decoder = jsonDecoder

        ensureBaseDirectories()
        loadIndex()
    }

    // MARK: - Persistence

    private func ensureBaseDirectories() {
        do {
            try fileManager.createDirectory(at: rootDirectoryURL, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: documentsStorageURL, withIntermediateDirectories: true)
        } catch {
            errorMessage = "Depolama dizini oluşturulamadı: \(error.localizedDescription)"
        }
    }

    private func loadIndex() {
        guard fileManager.fileExists(atPath: indexFileURL.path) else {
            folders = []
            documents = []
            itemOrder = []
            saveIndex()
            return
        }

        do {
            let data = try Data(contentsOf: indexFileURL)
            let index = try decoder.decode(LibraryIndex.self, from: data)
            folders = index.folders
            documents = index.documents
            itemOrder = index.itemOrder
            reconcileItemOrder()
        } catch {
            errorMessage = "Kütüphane indeksi okunamadı: \(error.localizedDescription)"
        }
    }

    private func saveIndex() {
        reconcileItemOrder()
        let index = LibraryIndex(
            schemaVersion: 2,
            folders: folders,
            documents: documents,
            itemOrder: itemOrder
        )
        do {
            let data = try encoder.encode(index)
            try data.write(to: indexFileURL, options: [.atomic])
        } catch {
            errorMessage = "Kütüphane indeksi kaydedilemedi: \(error.localizedDescription)"
        }
    }

    /// Ensures `itemOrder` contains every existing folder/document exactly once without stale IDs.
    private func reconcileItemOrder() {
        let validKeys = Set(
            folders.map { LibraryGridItem.folderKey($0.id) }
            + documents.map { LibraryGridItem.documentKey($0.id) }
        )

        var seen = Set<String>()
        var cleaned: [String] = []
        for key in itemOrder where validKeys.contains(key) {
            if seen.insert(key).inserted {
                cleaned.append(key)
            }
        }

        // Append any newly discovered folders first, then documents
        for folder in folders {
            let key = LibraryGridItem.folderKey(folder.id)
            if seen.insert(key).inserted {
                cleaned.append(key)
            }
        }
        for doc in documents {
            let key = LibraryGridItem.documentKey(doc.id)
            if seen.insert(key).inserted {
                cleaned.append(key)
            }
        }

        if itemOrder != cleaned {
            itemOrder = cleaned
        }
    }

    // MARK: - Custom Grid Ordering

    func orderIndex(for itemID: String) -> Int {
        itemOrder.firstIndex(of: itemID) ?? Int.max
    }

    func reorderGridItem(sourceID: String, targetID: String, persist: Bool = true) {
        guard sourceID != targetID else { return }
        reconcileItemOrder()
        guard let fromIndex = itemOrder.firstIndex(of: sourceID),
              let toIndex = itemOrder.firstIndex(of: targetID) else {
            return
        }
        let moved = itemOrder.remove(at: fromIndex)
        itemOrder.insert(moved, at: toIndex)
        if persist {
            saveIndex()
        }
    }

    func persistItemOrder() {
        saveIndex()
    }

    // MARK: - Directory Helpers

    func directoryURL(for documentID: UUID) -> URL {
        documentsStorageURL.appendingPathComponent(documentID.uuidString, isDirectory: true)
    }

    private func notebookPagesDirectoryURL(for documentID: UUID) -> URL {
        directoryURL(for: documentID).appendingPathComponent("pages", isDirectory: true)
    }

    private func pdfAnnotationsDirectoryURL(for documentID: UUID) -> URL {
        directoryURL(for: documentID).appendingPathComponent("annotations", isDirectory: true)
    }

    func notebookDrawingURL(documentID: UUID, pageID: UUID) -> URL {
        notebookPagesDirectoryURL(for: documentID)
            .appendingPathComponent("page_\(pageID.uuidString).drawing")
    }

    func pdfAnnotationURL(documentID: UUID, pageID: UUID) -> URL {
        pdfAnnotationsDirectoryURL(for: documentID)
            .appendingPathComponent("page_\(pageID.uuidString).drawing")
    }

    func legacyPDFAnnotationURL(documentID: UUID, pageIndex: Int) -> URL {
        pdfAnnotationsDirectoryURL(for: documentID)
            .appendingPathComponent("page_\(pageIndex).drawing")
    }

    func imagesDirectoryURL(for documentID: UUID) -> URL {
        directoryURL(for: documentID).appendingPathComponent("images", isDirectory: true)
    }

    func imageFileURL(documentID: UUID, fileName: String) -> URL {
        imagesDirectoryURL(for: documentID).appendingPathComponent(fileName)
    }

    func notebookImagesMetadataURL(documentID: UUID, pageID: UUID) -> URL {
        notebookPagesDirectoryURL(for: documentID)
            .appendingPathComponent("page_\(pageID.uuidString).images.json")
    }

    func pdfImagesMetadataURL(documentID: UUID, pageID: UUID) -> URL {
        pdfAnnotationsDirectoryURL(for: documentID)
            .appendingPathComponent("page_\(pageID.uuidString).images.json")
    }

    func legacyPDFImagesMetadataURL(documentID: UUID, pageIndex: Int) -> URL {
        pdfAnnotationsDirectoryURL(for: documentID)
            .appendingPathComponent("page_\(pageIndex).images.json")
    }

    func pdfMetadataURL(for documentID: UUID) -> URL {
        directoryURL(for: documentID).appendingPathComponent("pdf_metadata.json")
    }

    func pdfURL(for document: NoteDocument) -> URL? {
        guard document.kind == .pdf else { return nil }
        let fileName = document.pdfFileName ?? "source.pdf"
        return directoryURL(for: document.id).appendingPathComponent(fileName)
    }

    func thumbnailURL(for documentID: UUID) -> URL {
        directoryURL(for: documentID).appendingPathComponent("thumbnail.jpg")
    }

    // MARK: - Live Document Thumbnail Refresh

    /// Schedules a debounced background thumbnail render (used during active drawing/image edits on page 1)
    /// so `thumbnail.jpg` stays fresh without mutating `@Observable` state mid-stroke.
    func scheduleThumbnailRefresh(
        for documentID: UUID,
        delay: TimeInterval = 1.2,
        bumpVersion: Bool = false
    ) {
        pendingThumbnailTasks[documentID]?.cancel()
        pendingThumbnailTasks[documentID] = Task { [weak self] in
            let nanos = UInt64(max(delay, 0.05) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, let self else { return }
            self.pendingThumbnailTasks.removeValue(forKey: documentID)
            self.refreshThumbnailNow(for: documentID, bumpVersion: bumpVersion)
        }
    }

    /// Immediately invalidates the RAM cache, re-renders `thumbnail.jpg` off the Main Thread,
    /// and optionally bumps `thumbnailVersion` so Library cards refresh immediately.
    func refreshThumbnailNow(
        for documentID: UUID,
        bumpVersion: Bool = true
    ) {
        pendingThumbnailTasks[documentID]?.cancel()
        pendingThumbnailTasks.removeValue(forKey: documentID)

        guard let doc = document(for: documentID) else { return }
        ThumbnailGenerator.shared.invalidate(documentID: documentID)

        Task { [weak self] in
            guard let self else { return }
            _ = await ThumbnailGenerator.shared.regenerateThumbnail(for: doc, store: self)
            guard bumpVersion,
                  let idx = self.documents.firstIndex(where: { $0.id == documentID }) else {
                return
            }
            self.documents[idx].thumbnailVersion &+= 1
            self.saveIndex()
        }
    }

    // MARK: - Queries

    func document(for id: UUID) -> NoteDocument? {
        documents.first(where: { $0.id == id })
    }

    func folder(for id: UUID?) -> NoteFolder? {
        guard let id else { return nil }
        return folders.first(where: { $0.id == id })
    }

    func documentCount(in folderID: UUID) -> Int {
        documents.filter { $0.folderID == folderID }.count
    }

    var favoritesCount: Int {
        documents.filter(\.isFavorite).count
    }

    // MARK: - Folder CRUD

    @discardableResult
    func createFolder(name: String, color: FolderColor) -> NoteFolder {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = NoteFolder(
            name: trimmed.isEmpty ? "Yeni Klasör" : trimmed,
            color: color
        )
        folders.insert(folder, at: 0)
        itemOrder.insert(LibraryGridItem.folderKey(folder.id), at: 0)
        saveIndex()
        return folder
    }

    func renameFolder(_ folderID: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = folders.firstIndex(where: { $0.id == folderID }) else {
            return
        }
        folders[index].name = trimmed
        saveIndex()
    }

    func updateFolderColor(_ folderID: UUID, to color: FolderColor) {
        guard let index = folders.firstIndex(where: { $0.id == folderID }) else { return }
        folders[index].color = color
        saveIndex()
    }

    func deleteFolder(_ folderID: UUID) {
        folders.removeAll { $0.id == folderID }
        itemOrder.removeAll { $0 == LibraryGridItem.folderKey(folderID) }
        for index in documents.indices where documents[index].folderID == folderID {
            documents[index].folderID = nil
        }
        saveIndex()
    }

    // MARK: - Document CRUD

    @discardableResult
    func createNotebook(
        title: String,
        folderID: UUID?,
        style: PaperTemplateStyle
    ) -> NoteDocument {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmed.isEmpty ? "Adsız Defter" : trimmed

        let doc = NoteDocument(
            title: finalTitle,
            kind: .notebook,
            folderID: folderID,
            paperColor: style.paperColor,
            paperTemplate: style.paperTemplate,
            pageSizePreset: style.pageSizePreset,
            pageOrientation: style.pageOrientation,
            templateSpacing: style.clampedSpacing,
            lineOpacity: style.lineOpacity,
            pages: [NotebookPage()]
        )

        do {
            try fileManager.createDirectory(
                at: notebookPagesDirectoryURL(for: doc.id),
                withIntermediateDirectories: true
            )
        } catch {
            errorMessage = "Defter dizini oluşturulamadı: \(error.localizedDescription)"
        }

        documents.insert(doc, at: 0)
        itemOrder.insert(LibraryGridItem.documentKey(doc.id), at: 0)
        saveIndex()
        refreshThumbnailNow(for: doc.id, bumpVersion: true)
        return doc
    }

    @discardableResult
    func createNotebook(
        title: String,
        folderID: UUID?,
        paperColor: PaperColor,
        paperTemplate: PaperTemplate,
        orientation: PageOrientation
    ) -> NoteDocument {
        createNotebook(
            title: title,
            folderID: folderID,
            style: PaperTemplateStyle(
                paperColor: paperColor,
                paperTemplate: paperTemplate,
                pageSizePreset: .a4,
                pageOrientation: orientation
            )
        )
    }

    @discardableResult
    func importPDF(from sourceURL: URL, into folderID: UUID? = nil) throws -> NoteDocument {
        let needsAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if needsAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let docID = UUID()
        let docDir = directoryURL(for: docID)
        let annotationsDir = pdfAnnotationsDirectoryURL(for: docID)
        let destinationURL = docDir.appendingPathComponent("source.pdf")

        try fileManager.createDirectory(at: docDir, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: annotationsDir, withIntermediateDirectories: true)

        if fileManager.fileExists(atPath: destinationURL.path) {
            try fileManager.removeItem(at: destinationURL)
        }
        try fileManager.copyItem(at: sourceURL, to: destinationURL)

        guard let pdfDoc = PDFDocument(url: destinationURL) else {
            try? fileManager.removeItem(at: docDir)
            throw NSError(
                domain: "com.kewelhear.niranotes",
                code: 1001,
                userInfo: [NSLocalizedDescriptionKey: "Seçilen dosya geçerli bir PDF belgesi değil."]
            )
        }

        let rawTitle = sourceURL.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let title = rawTitle.isEmpty ? "PDF Belgesi" : rawTitle

        let pageCount = max(pdfDoc.pageCount, 1)
        let pageIDs = (0..<pageCount).map { _ in UUID() }

        let document = NoteDocument(
            id: docID,
            title: title,
            kind: .pdf,
            folderID: folderID,
            pages: [],
            pdfFileName: "source.pdf",
            pdfPageCount: pageCount,
            pdfPageIDs: pageIDs,
            lastViewedPageIndex: 0
        )

        persistPDFPageMetadata(pageIDs: pageIDs, for: docID)
        documents.insert(document, at: 0)
        itemOrder.insert(LibraryGridItem.documentKey(document.id), at: 0)
        saveIndex()
        refreshThumbnailNow(for: document.id, bumpVersion: true)
        return document
    }

    @discardableResult
    func importPDFAsync(from sourceURL: URL, into folderID: UUID? = nil) async throws -> NoteDocument {
        let docID = UUID()
        let docDir = directoryURL(for: docID)
        let annotationsDir = pdfAnnotationsDirectoryURL(for: docID)
        let destinationURL = docDir.appendingPathComponent("source.pdf")

        let pageCount: Int = try await Task.detached(priority: .userInitiated) {
            let needsAccess = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if needsAccess {
                    sourceURL.stopAccessingSecurityScopedResource()
                }
            }

            let fm = FileManager.default
            try fm.createDirectory(at: docDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: annotationsDir, withIntermediateDirectories: true)

            if fm.fileExists(atPath: destinationURL.path) {
                try fm.removeItem(at: destinationURL)
            }
            try fm.copyItem(at: sourceURL, to: destinationURL)

            guard let pdfDoc = PDFDocument(url: destinationURL) else {
                try? fm.removeItem(at: docDir)
                throw NSError(
                    domain: "com.kewelhear.niranotes",
                    code: 1001,
                    userInfo: [NSLocalizedDescriptionKey: "Seçilen dosya geçerli bir PDF belgesi değil."]
                )
            }

            return max(pdfDoc.pageCount, 1)
        }.value

        let rawTitle = sourceURL.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let title = rawTitle.isEmpty ? "PDF Belgesi" : rawTitle
        let pageIDs = (0..<pageCount).map { _ in UUID() }

        let document = NoteDocument(
            id: docID,
            title: title,
            kind: .pdf,
            folderID: folderID,
            pages: [],
            pdfFileName: "source.pdf",
            pdfPageCount: pageCount,
            pdfPageIDs: pageIDs,
            lastViewedPageIndex: 0
        )

        persistPDFPageMetadata(pageIDs: pageIDs, for: docID)
        documents.insert(document, at: 0)
        itemOrder.insert(LibraryGridItem.documentKey(document.id), at: 0)
        saveIndex()
        refreshThumbnailNow(for: document.id, bumpVersion: true)
        return document
    }

    func deleteDocument(_ documentID: UUID) {
        pendingThumbnailTasks[documentID]?.cancel()
        pendingThumbnailTasks.removeValue(forKey: documentID)
        let docDir = directoryURL(for: documentID)
        if fileManager.fileExists(atPath: docDir.path) {
            try? fileManager.removeItem(at: docDir)
        }
        ThumbnailGenerator.shared.invalidate(documentID: documentID)
        documents.removeAll { $0.id == documentID }
        itemOrder.removeAll { $0 == LibraryGridItem.documentKey(documentID) }
        saveIndex()
    }

    func toggleFavorite(_ documentID: UUID) {
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        documents[index].isFavorite.toggle()
        saveIndex()
    }

    func renameDocument(_ documentID: UUID, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = documents.firstIndex(where: { $0.id == documentID }) else {
            return
        }
        documents[index].title = trimmed
        documents[index].updatedAt = Date()
        saveIndex()
    }

    func moveDocument(_ documentID: UUID, toFolder folderID: UUID?) {
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        documents[index].folderID = folderID
        saveIndex()
    }

    func touchDocument(_ documentID: UUID) {
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        documents[index].updatedAt = Date()
        saveIndex()
    }

    func updateLastViewedPage(documentID: UUID, pageIndex: Int) {
        guard let index = documents.firstIndex(where: { $0.id == documentID }) else { return }
        let clamped = max(0, min(pageIndex, max(documents[index].pageCount - 1, 0)))
        if documents[index].lastViewedPageIndex != clamped {
            documents[index].lastViewedPageIndex = clamped
            saveIndex()
        }
    }

    // MARK: - Notebook Pages

    @discardableResult
    func addPage(
        to documentID: UUID,
        after index: Int? = nil,
        customStyle: PaperTemplateStyle? = nil
    ) -> NotebookPage? {
        guard let docIndex = documents.firstIndex(where: { $0.id == documentID }),
              documents[docIndex].kind == .notebook else {
            return nil
        }

        let inheritedStyle: PaperTemplateStyle?
        if let customStyle {
            inheritedStyle = customStyle
        } else if let insertAfter = index,
                  insertAfter >= 0,
                  insertAfter < documents[docIndex].pages.count {
            inheritedStyle = documents[docIndex].pages[insertAfter].customStyle
        } else {
            inheritedStyle = documents[docIndex].pages.last?.customStyle
        }

        let newPage = NotebookPage(customStyle: inheritedStyle)
        if let insertAfter = index, insertAfter >= 0, insertAfter < documents[docIndex].pages.count {
            documents[docIndex].pages.insert(newPage, at: insertAfter + 1)
        } else {
            documents[docIndex].pages.append(newPage)
        }
        documents[docIndex].updatedAt = Date()
        saveIndex()
        return newPage
    }

    func deletePage(pageID: UUID, from documentID: UUID) {
        guard let docIndex = documents.firstIndex(where: { $0.id == documentID }),
              documents[docIndex].kind == .notebook,
              documents[docIndex].pages.count > 1 else {
            return
        }

        let deletedWasFirstPage = documents[docIndex].pages.first?.id == pageID
        documents[docIndex].pages.removeAll { $0.id == pageID }
        let drawingURL = notebookDrawingURL(documentID: documentID, pageID: pageID)
        if fileManager.fileExists(atPath: drawingURL.path) {
            try? fileManager.removeItem(at: drawingURL)
        }
        let imagesMetaURL = notebookImagesMetadataURL(documentID: documentID, pageID: pageID)
        let pageImages = Self.readPageImages(at: imagesMetaURL)
        for item in pageImages {
            deletePageImageAsset(fileName: item.fileName, documentID: documentID)
        }
        if fileManager.fileExists(atPath: imagesMetaURL.path) {
            try? fileManager.removeItem(at: imagesMetaURL)
        }
        documents[docIndex].updatedAt = Date()
        saveIndex()
        if deletedWasFirstPage {
            refreshThumbnailNow(for: documentID, bumpVersion: true)
        }
    }

    func updateNotebookPaper(
        documentID: UUID,
        template: PaperTemplate? = nil,
        color: PaperColor? = nil
    ) {
        guard let docIndex = documents.firstIndex(where: { $0.id == documentID }),
              documents[docIndex].kind == .notebook else {
            return
        }
        var changed = false
        if let template, documents[docIndex].paperTemplate != template {
            documents[docIndex].paperTemplate = template
            changed = true
        }
        if let color, documents[docIndex].paperColor != color {
            documents[docIndex].paperColor = color
            changed = true
        }
        if changed {
            documents[docIndex].updatedAt = Date()
            saveIndex()
            refreshThumbnailNow(for: documentID, bumpVersion: true)
        }
    }

    /// Applies a full `PaperTemplateStyle` (page size, orientation, template, spacing, opacity, color)
    /// either to a single page (`customStyle`) or across the entire notebook.
    func applyPaperStyle(
        _ style: PaperTemplateStyle,
        to documentID: UUID,
        pageID: UUID?,
        scope: TemplateApplyScope
    ) {
        guard let docIndex = documents.firstIndex(where: { $0.id == documentID }),
              documents[docIndex].kind == .notebook else {
            return
        }

        let affectsFirstPage: Bool
        switch scope {
        case .currentPageOnly:
            if let pageID,
               let pageIndex = documents[docIndex].pages.firstIndex(where: { $0.id == pageID }) {
                documents[docIndex].pages[pageIndex].customStyle = style
                affectsFirstPage = (pageIndex == 0)
            } else {
                affectsFirstPage = false
            }

        case .entireNotebook:
            documents[docIndex].paperColor = style.paperColor
            documents[docIndex].paperTemplate = style.paperTemplate
            documents[docIndex].pageSizePreset = style.pageSizePreset
            documents[docIndex].pageOrientation = style.pageOrientation
            documents[docIndex].templateSpacing = style.clampedSpacing
            documents[docIndex].lineOpacity = style.lineOpacity
            for idx in documents[docIndex].pages.indices {
                documents[docIndex].pages[idx].customStyle = nil
            }
            affectsFirstPage = true
        }

        documents[docIndex].updatedAt = Date()
        saveIndex()
        if affectsFirstPage {
            refreshThumbnailNow(for: documentID, bumpVersion: true)
        }
    }

    /// Duplicates a notebook page along with its custom style, PencilKit drawing, and placed image attachments.
    @discardableResult
    func duplicatePage(pageID: UUID, in documentID: UUID) -> NotebookPage? {
        guard let docIndex = documents.firstIndex(where: { $0.id == documentID }),
              documents[docIndex].kind == .notebook,
              let sourceIndex = documents[docIndex].pages.firstIndex(where: { $0.id == pageID }) else {
            return nil
        }

        let sourceStyle = documents[docIndex].pages[sourceIndex].customStyle
        let duplicatedPage = NotebookPage(customStyle: sourceStyle)
        documents[docIndex].pages.insert(duplicatedPage, at: sourceIndex + 1)

        // Copy drawing file if it exists
        let srcDrawingURL = notebookDrawingURL(documentID: documentID, pageID: pageID)
        let dstDrawingURL = notebookDrawingURL(documentID: documentID, pageID: duplicatedPage.id)
        if fileManager.fileExists(atPath: srcDrawingURL.path) {
            try? fileManager.copyItem(at: srcDrawingURL, to: dstDrawingURL)
        }

        // Duplicate image attachments metadata and image files so deleting one page never breaks the copy
        let srcMetaURL = notebookImagesMetadataURL(documentID: documentID, pageID: pageID)
        let dstMetaURL = notebookImagesMetadataURL(documentID: documentID, pageID: duplicatedPage.id)
        let existingImages = Self.readPageImages(at: srcMetaURL)
        if !existingImages.isEmpty {
            let imagesDir = imagesDirectoryURL(for: documentID)
            var copiedAttachments: [PageImageAttachment] = []
            for item in existingImages {
                let srcImg = imagesDir.appendingPathComponent(item.fileName)
                let newFileName = "img_\(UUID().uuidString).jpg"
                let dstImg = imagesDir.appendingPathComponent(newFileName)
                if fileManager.fileExists(atPath: srcImg.path),
                   (try? fileManager.copyItem(at: srcImg, to: dstImg)) != nil {
                    copiedAttachments.append(
                        PageImageAttachment(
                            id: UUID(),
                            fileName: newFileName,
                            centerX: item.centerX,
                            centerY: item.centerY,
                            width: item.width,
                            height: item.height,
                            rotationRadians: item.rotationRadians,
                            zIndex: item.zIndex
                        )
                    )
                }
            }
            if !copiedAttachments.isEmpty {
                savePageImagesMetadata(copiedAttachments, to: dstMetaURL, documentID: documentID)
            }
        }

        documents[docIndex].updatedAt = Date()
        saveIndex()
        return duplicatedPage
    }

    // MARK: - PencilKit Drawing Persistence

    private static let drawingWriteQueue = DispatchQueue(
        label: "com.kewelhear.niranotes.drawingWrite",
        qos: .utility
    )

    func flushPendingDrawingWrites() {
        Self.drawingWriteQueue.sync {}
    }

    func awaitPendingDrawingWrites() async {
        await withCheckedContinuation { continuation in
            Self.drawingWriteQueue.async {
                continuation.resume()
            }
        }
    }

    nonisolated static func readDrawing(at url: URL) -> PKDrawing {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let drawing = try? PKDrawing(data: data) else {
            return PKDrawing()
        }
        return drawing
    }

    /// Scales a canonical 1x drawing up into a supersampled `PKCanvasView` coordinate space (e.g. 2.5x),
    /// with a defensive bounds check so already-scaled drawings are never double-scaled.
    nonisolated static func toSupersampledDrawing(
        _ drawing: PKDrawing,
        pageSize: CGSize,
        multiplier: CGFloat
    ) -> PKDrawing {
        guard !drawing.strokes.isEmpty, abs(multiplier - 1.0) > 0.01 else { return drawing }
        let b = drawing.bounds
        // Safety guard: if strokes already extend far past canonical page bounds, avoid double-scaling
        if pageSize.width > 10 && pageSize.height > 10 &&
            (b.maxX > pageSize.width * 1.45 || b.maxY > pageSize.height * 1.45) {
            return drawing
        }
        return drawing.transformed(using: CGAffineTransform(scaleX: multiplier, y: multiplier))
    }

    /// Ensures a persisted drawing fits canonical 1x `pageSize` bounds for PDF export and snapshots.
    nonisolated static func normalizedCanonicalDrawing(
        _ drawing: PKDrawing,
        forPageSize pageSize: CGSize,
        supersampleMultiplier: CGFloat = 2.5
    ) -> PKDrawing {
        guard !drawing.strokes.isEmpty,
              pageSize.width > 10,
              pageSize.height > 10 else {
            return drawing
        }
        let b = drawing.bounds
        if b.maxX > pageSize.width * 1.45 || b.maxY > pageSize.height * 1.45 {
            let inv = 1.0 / max(supersampleMultiplier, 0.01)
            return drawing.transformed(using: CGAffineTransform(scaleX: inv, y: inv))
        }
        return drawing
    }

    func loadNotebookDrawing(documentID: UUID, pageID: UUID) -> PKDrawing {
        Self.readDrawing(at: notebookDrawingURL(documentID: documentID, pageID: pageID))
    }

    /// Persists a notebook page's `PKDrawing` silently in canonical 1x coordinates on a background queue
    /// so SwiftUI's scroll/zoom state is NEVER disturbed and all exports/legacy drawings stay 100% compatible.
    func saveNotebookDrawing(
        _ drawing: PKDrawing,
        documentID: UUID,
        pageID: UUID,
        canvasScale: CGFloat = 1.0,
        synchronous: Bool = false
    ) {
        let dir = notebookPagesDirectoryURL(for: documentID)
        let url = notebookDrawingURL(documentID: documentID, pageID: pageID)

        let writeBlock = {
            let canonical: PKDrawing
            if abs(canvasScale - 1.0) > 0.01 && !drawing.strokes.isEmpty {
                let inv = 1.0 / max(canvasScale, 0.01)
                canonical = drawing.transformed(using: CGAffineTransform(scaleX: inv, y: inv))
            } else {
                canonical = drawing
            }
            let data = canonical.dataRepresentation()
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: url, options: [.atomic])
        }

        if synchronous {
            Self.drawingWriteQueue.sync(execute: writeBlock)
        } else {
            Self.drawingWriteQueue.async(execute: writeBlock)
        }

        if document(for: documentID)?.pages.first?.id == pageID {
            scheduleThumbnailRefresh(for: documentID, delay: 1.4, bumpVersion: false)
        }
    }

    func loadPDFAnnotation(documentID: UUID, pageID: UUID) -> PKDrawing {
        let url = pdfAnnotationURL(documentID: documentID, pageID: pageID)
        guard fileManager.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let drawing = try? PKDrawing(data: data) else {
            return PKDrawing()
        }
        return drawing
    }

    /// Persists a PDF page's `PKDrawing` silently in canonical 1x coordinates keyed by its stable page UUID
    /// so zoom level, scroll offset, and page reordering never disturb or misalign annotations.
    func savePDFAnnotation(
        _ drawing: PKDrawing,
        documentID: UUID,
        pageID: UUID,
        canvasScale: CGFloat = 1.0,
        synchronous: Bool = false
    ) {
        let dir = pdfAnnotationsDirectoryURL(for: documentID)
        let url = pdfAnnotationURL(documentID: documentID, pageID: pageID)
        let isEmpty = drawing.strokes.isEmpty

        let writeBlock = {
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if isEmpty {
                if fm.fileExists(atPath: url.path) {
                    try? fm.removeItem(at: url)
                }
            } else {
                let canonical: PKDrawing
                if abs(canvasScale - 1.0) > 0.01 {
                    let inv = 1.0 / max(canvasScale, 0.01)
                    canonical = drawing.transformed(using: CGAffineTransform(scaleX: inv, y: inv))
                } else {
                    canonical = drawing
                }
                let data = canonical.dataRepresentation()
                try? data.write(to: url, options: [.atomic])
            }
        }

        if synchronous {
            Self.drawingWriteQueue.sync(execute: writeBlock)
        } else {
            Self.drawingWriteQueue.async(execute: writeBlock)
        }

        if document(for: documentID)?.pdfPageIDs.first == pageID {
            scheduleThumbnailRefresh(for: documentID, delay: 1.4, bumpVersion: false)
        }
    }

    // MARK: - PDF Page UUID Mapping, Legacy Migration & Structural Mutations

    private struct PDFPageMetadataRecord: Codable {
        var pageIDs: [UUID]
    }

    private func persistPDFPageMetadata(pageIDs: [UUID], for documentID: UUID) {
        let url = pdfMetadataURL(for: documentID)
        let dir = url.deletingLastPathComponent()
        let record = PDFPageMetadataRecord(pageIDs: pageIDs)
        guard let data = try? encoder.encode(record) else { return }
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic])
    }

    private func readPDFPageMetadata(for documentID: UUID) -> [UUID]? {
        let url = pdfMetadataURL(for: documentID)
        guard fileManager.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let record = try? decoder.decode(PDFPageMetadataRecord.self, from: data),
              !record.pageIDs.isEmpty else {
            return nil
        }
        return record.pageIDs
    }

    /// Ensures a PDF document has a 1:1 `pdfPageIDs: [UUID]` array matching `actualPageCount`,
    /// safely migrating any legacy index-based `page_0.drawing` / `page_0.images.json` files to UUID filenames.
    @discardableResult
    func ensurePDFPageIDs(for documentID: UUID, actualPageCount: Int? = nil) -> [UUID] {
        guard let docIndex = documents.firstIndex(where: { $0.id == documentID }),
              documents[docIndex].kind == .pdf else {
            return []
        }

        flushPendingDrawingWrites()

        let resolvedCount: Int
        if let actualPageCount, actualPageCount > 0 {
            resolvedCount = actualPageCount
        } else if let pdfURL = pdfURL(for: documents[docIndex]),
                  let pdfDoc = PDFDocument(url: pdfURL),
                  pdfDoc.pageCount > 0 {
            resolvedCount = pdfDoc.pageCount
        } else {
            resolvedCount = max(documents[docIndex].pdfPageCount, 1)
        }

        var ids = documents[docIndex].pdfPageIDs
        var didChange = false

        if ids.isEmpty, let diskIDs = readPDFPageMetadata(for: documentID), !diskIDs.isEmpty {
            ids = diskIDs
            didChange = true
        }

        let wasUnmigrated = ids.isEmpty

        if ids.count < resolvedCount {
            let startIdx = ids.count
            for idx in startIdx..<resolvedCount {
                let newID = UUID()
                ids.append(newID)
                migrateLegacyPDFPageFilesIfNeeded(documentID: documentID, legacyIndex: idx, toPageID: newID)
            }
            didChange = true
        } else if ids.count > resolvedCount {
            ids = Array(ids.prefix(resolvedCount))
            didChange = true
        }

        // Also sweep any leftover legacy index files if this was a first-time migration
        if wasUnmigrated {
            for (idx, pageID) in ids.enumerated() {
                migrateLegacyPDFPageFilesIfNeeded(documentID: documentID, legacyIndex: idx, toPageID: pageID)
            }
        }

        if documents[docIndex].pdfPageCount != resolvedCount {
            documents[docIndex].pdfPageCount = resolvedCount
            didChange = true
        }

        if didChange {
            documents[docIndex].pdfPageIDs = ids
            persistPDFPageMetadata(pageIDs: ids, for: documentID)
            saveIndex()
        }

        return ids
    }

    private func migrateLegacyPDFPageFilesIfNeeded(
        documentID: UUID,
        legacyIndex: Int,
        toPageID pageID: UUID
    ) {
        let oldDrawing = legacyPDFAnnotationURL(documentID: documentID, pageIndex: legacyIndex)
        let newDrawing = pdfAnnotationURL(documentID: documentID, pageID: pageID)
        if fileManager.fileExists(atPath: oldDrawing.path),
           !fileManager.fileExists(atPath: newDrawing.path) {
            try? fileManager.moveItem(at: oldDrawing, to: newDrawing)
        }

        let oldImages = legacyPDFImagesMetadataURL(documentID: documentID, pageIndex: legacyIndex)
        let newImages = pdfImagesMetadataURL(documentID: documentID, pageID: pageID)
        if fileManager.fileExists(atPath: oldImages.path),
           !fileManager.fileExists(atPath: newImages.path) {
            try? fileManager.moveItem(at: oldImages, to: newImages)
        }
    }

    /// Inserts a vector blank/templated page matching the reference PDF page's real bounds (`mediaBox`),
    /// writes the PDF atomically off the Main Thread, and inserts a new stable UUID at the exact same index.
    @discardableResult
    func insertTemplatePageInPDF(
        documentID: UUID,
        at insertionIndex: Int,
        referencePageIndex: Int,
        style: PaperTemplateStyle
    ) async throws -> (pageIndex: Int, pageID: UUID) {
        await awaitPendingDrawingWrites()
        guard let docIndex = documents.firstIndex(where: { $0.id == documentID }),
              documents[docIndex].kind == .pdf,
              let pdfURL = pdfURL(for: documents[docIndex]),
              fileManager.fileExists(atPath: pdfURL.path) else {
            throw PDFPageMutationError.missingPDFFile
        }

        var pageIDs = ensurePDFPageIDs(for: documentID)
        let clampedInsert = min(max(insertionIndex, 0), pageIDs.count)
        let clampedRef = min(max(referencePageIndex, 0), max(pageIDs.count - 1, 0))

        let newTotalCount: Int = try await Task.detached(priority: .userInitiated) {
            guard let pdfDoc = PDFDocument(url: pdfURL), pdfDoc.pageCount > 0 else {
                throw PDFPageMutationError.unreadablePDF
            }
            let safeRef = min(clampedRef, pdfDoc.pageCount - 1)
            let targetSize = PDFPageMutationService.referenceVisualSize(for: pdfDoc.page(at: safeRef))
            guard let newPage = PDFPageMutationService.makeTemplatePDFPage(
                targetVisualSize: targetSize,
                style: style
            ) else {
                throw PDFPageMutationError.templateGenerationFailed
            }

            let safeInsert = min(max(clampedInsert, 0), pdfDoc.pageCount)
            pdfDoc.insert(newPage, at: safeInsert)
            try PDFPageMutationService.writePDFDocumentAtomically(pdfDoc, to: pdfURL)
            return pdfDoc.pageCount
        }.value

        guard let freshIdx = documents.firstIndex(where: { $0.id == documentID }) else {
            throw PDFPageMutationError.missingPDFFile
        }

        let newID = UUID()
        let finalInsert = min(max(clampedInsert, 0), pageIDs.count)
        pageIDs.insert(newID, at: finalInsert)
        if pageIDs.count < newTotalCount {
            while pageIDs.count < newTotalCount {
                pageIDs.append(UUID())
            }
        }

        documents[freshIdx].pdfPageIDs = pageIDs
        documents[freshIdx].pdfPageCount = newTotalCount
        documents[freshIdx].pdfRevision &+= 1
        documents[freshIdx].updatedAt = Date()
        persistPDFPageMetadata(pageIDs: pageIDs, for: documentID)
        saveIndex()

        if finalInsert == 0 {
            refreshThumbnailNow(for: documentID, bumpVersion: true)
        }
        return (finalInsert, newID)
    }

    /// Duplicates a PDF page along with its PencilKit drawing and placed image attachments.
    @discardableResult
    func duplicatePDFPage(
        documentID: UUID,
        at sourceIndex: Int
    ) async throws -> (pageIndex: Int, pageID: UUID) {
        await awaitPendingDrawingWrites()
        guard let docIndex = documents.firstIndex(where: { $0.id == documentID }),
              documents[docIndex].kind == .pdf,
              let pdfURL = pdfURL(for: documents[docIndex]),
              fileManager.fileExists(atPath: pdfURL.path) else {
            throw PDFPageMutationError.missingPDFFile
        }

        var pageIDs = ensurePDFPageIDs(for: documentID)
        guard sourceIndex >= 0, sourceIndex < pageIDs.count else {
            throw PDFPageMutationError.invalidPageIndex
        }

        let sourcePageID = pageIDs[sourceIndex]
        let newPageID = UUID()
        let srcDrawingURL = pdfAnnotationURL(documentID: documentID, pageID: sourcePageID)
        let dstDrawingURL = pdfAnnotationURL(documentID: documentID, pageID: newPageID)
        let srcImagesMetaURL = pdfImagesMetadataURL(documentID: documentID, pageID: sourcePageID)
        let dstImagesMetaURL = pdfImagesMetadataURL(documentID: documentID, pageID: newPageID)
        let imagesDir = imagesDirectoryURL(for: documentID)

        let newTotalCount: Int = try await Task.detached(priority: .userInitiated) {
            guard let pdfDoc = PDFDocument(url: pdfURL),
                  sourceIndex < pdfDoc.pageCount,
                  let sourcePage = pdfDoc.page(at: sourceIndex) else {
                throw PDFPageMutationError.unreadablePDF
            }
            guard let clonedPage = PDFPageMutationService.clonePDFPage(sourcePage) else {
                throw PDFPageMutationError.pageCloneFailed
            }

            pdfDoc.insert(clonedPage, at: sourceIndex + 1)
            try PDFPageMutationService.writePDFDocumentAtomically(pdfDoc, to: pdfURL)

            let fm = FileManager.default
            // Copy PencilKit drawing if present
            if fm.fileExists(atPath: srcDrawingURL.path) {
                try? fm.copyItem(at: srcDrawingURL, to: dstDrawingURL)
            }

            // Copy placed image assets & metadata independently so deleting one page never breaks the copy
            let existingImages = LibraryStore.readPageImages(at: srcImagesMetaURL)
            if !existingImages.isEmpty {
                var copiedAttachments: [PageImageAttachment] = []
                for item in existingImages {
                    let srcImg = imagesDir.appendingPathComponent(item.fileName)
                    let newFileName = "img_\(UUID().uuidString).jpg"
                    let dstImg = imagesDir.appendingPathComponent(newFileName)
                    if fm.fileExists(atPath: srcImg.path),
                       (try? fm.copyItem(at: srcImg, to: dstImg)) != nil {
                        copiedAttachments.append(
                            PageImageAttachment(
                                id: UUID(),
                                fileName: newFileName,
                                centerX: item.centerX,
                                centerY: item.centerY,
                                width: item.width,
                                height: item.height,
                                rotationRadians: item.rotationRadians,
                                zIndex: item.zIndex
                            )
                        )
                    }
                }
                if !copiedAttachments.isEmpty,
                   let encoded = try? JSONEncoder().encode(copiedAttachments) {
                    try? encoded.write(to: dstImagesMetaURL, options: [.atomic])
                }
            }

            return pdfDoc.pageCount
        }.value

        guard let freshIdx = documents.firstIndex(where: { $0.id == documentID }) else {
            throw PDFPageMutationError.missingPDFFile
        }

        let insertAt = min(sourceIndex + 1, pageIDs.count)
        pageIDs.insert(newPageID, at: insertAt)

        documents[freshIdx].pdfPageIDs = pageIDs
        documents[freshIdx].pdfPageCount = newTotalCount
        documents[freshIdx].pdfRevision &+= 1
        documents[freshIdx].updatedAt = Date()
        persistPDFPageMetadata(pageIDs: pageIDs, for: documentID)
        saveIndex()

        return (insertAt, newPageID)
    }

    /// Rotates a PDF page 90° clockwise along with its aligned PencilKit drawing & placed images.
    func rotatePDFPage(
        documentID: UUID,
        at pageIndex: Int
    ) async throws {
        await awaitPendingDrawingWrites()
        guard let docIndex = documents.firstIndex(where: { $0.id == documentID }),
              documents[docIndex].kind == .pdf,
              let pdfURL = pdfURL(for: documents[docIndex]),
              fileManager.fileExists(atPath: pdfURL.path) else {
            throw PDFPageMutationError.missingPDFFile
        }

        let pageIDs = ensurePDFPageIDs(for: documentID)
        guard pageIndex >= 0, pageIndex < pageIDs.count else {
            throw PDFPageMutationError.invalidPageIndex
        }

        let pageID = pageIDs[pageIndex]
        let drawingURL = pdfAnnotationURL(documentID: documentID, pageID: pageID)
        let imagesMetaURL = pdfImagesMetadataURL(documentID: documentID, pageID: pageID)

        try await Task.detached(priority: .userInitiated) {
            guard let pdfDoc = PDFDocument(url: pdfURL),
                  pageIndex < pdfDoc.pageCount,
                  let page = pdfDoc.page(at: pageIndex) else {
                throw PDFPageMutationError.unreadablePDF
            }

            let oldCanonical = PDFPageGeometry.canonicalCanvasSize(for: page)
            page.rotation = (page.rotation + 90) % 360
            let newCanonical = PDFPageGeometry.canonicalCanvasSize(for: page)

            try PDFPageMutationService.writePDFDocumentAtomically(pdfDoc, to: pdfURL)

            PDFPageMutationService.rotateAnnotations90CW(
                drawingURL: drawingURL,
                imagesMetadataURL: imagesMetaURL,
                oldCanonicalSize: oldCanonical,
                newCanonicalSize: newCanonical
            )
        }.value

        guard let freshIdx = documents.firstIndex(where: { $0.id == documentID }) else { return }
        documents[freshIdx].pdfRevision &+= 1
        documents[freshIdx].updatedAt = Date()
        saveIndex()

        if pageIndex == 0 {
            refreshThumbnailNow(for: documentID, bumpVersion: true)
        }
    }

    /// Deletes a PDF page and cleans up its UUID-keyed drawing & placed image assets.
    /// Prevents deleting the last remaining page.
    func deletePDFPage(
        documentID: UUID,
        at pageIndex: Int
    ) async throws {
        await awaitPendingDrawingWrites()
        guard let docIndex = documents.firstIndex(where: { $0.id == documentID }),
              documents[docIndex].kind == .pdf,
              let pdfURL = pdfURL(for: documents[docIndex]),
              fileManager.fileExists(atPath: pdfURL.path) else {
            throw PDFPageMutationError.missingPDFFile
        }

        var pageIDs = ensurePDFPageIDs(for: documentID)
        guard pageIDs.count > 1 else {
            throw PDFPageMutationError.cannotDeleteLastPage
        }
        guard pageIndex >= 0, pageIndex < pageIDs.count else {
            throw PDFPageMutationError.invalidPageIndex
        }

        let removedPageID = pageIDs[pageIndex]
        let drawingURL = pdfAnnotationURL(documentID: documentID, pageID: removedPageID)
        let imagesMetaURL = pdfImagesMetadataURL(documentID: documentID, pageID: removedPageID)
        let imagesDir = imagesDirectoryURL(for: documentID)

        let newTotalCount: Int = try await Task.detached(priority: .userInitiated) {
            guard let pdfDoc = PDFDocument(url: pdfURL) else {
                throw PDFPageMutationError.unreadablePDF
            }
            guard pdfDoc.pageCount > 1 else {
                throw PDFPageMutationError.cannotDeleteLastPage
            }
            guard pageIndex < pdfDoc.pageCount else {
                throw PDFPageMutationError.invalidPageIndex
            }

            pdfDoc.removePage(at: pageIndex)
            try PDFPageMutationService.writePDFDocumentAtomically(pdfDoc, to: pdfURL)

            let fm = FileManager.default
            if fm.fileExists(atPath: drawingURL.path) {
                try? fm.removeItem(at: drawingURL)
            }
            let pageImages = LibraryStore.readPageImages(at: imagesMetaURL)
            for item in pageImages {
                let assetURL = imagesDir.appendingPathComponent(item.fileName)
                if fm.fileExists(atPath: assetURL.path) {
                    try? fm.removeItem(at: assetURL)
                }
            }
            if fm.fileExists(atPath: imagesMetaURL.path) {
                try? fm.removeItem(at: imagesMetaURL)
            }

            return pdfDoc.pageCount
        }.value

        guard let freshIdx = documents.firstIndex(where: { $0.id == documentID }) else { return }
        pageIDs.remove(at: pageIndex)

        documents[freshIdx].pdfPageIDs = pageIDs
        documents[freshIdx].pdfPageCount = newTotalCount
        documents[freshIdx].lastViewedPageIndex = min(
            documents[freshIdx].lastViewedPageIndex,
            max(newTotalCount - 1, 0)
        )
        documents[freshIdx].pdfRevision &+= 1
        documents[freshIdx].updatedAt = Date()
        persistPDFPageMetadata(pageIDs: pageIDs, for: documentID)
        saveIndex()

        if pageIndex == 0 {
            refreshThumbnailNow(for: documentID, bumpVersion: true)
        }
    }

    /// Reorders a PDF page from `sourceIndex` to `destinationIndex` in both `PDFDocument` and `pdfPageIDs`,
    /// keeping every page's PencilKit drawings & placed images locked to their exact page UUID.
    func movePDFPage(
        documentID: UUID,
        from sourceIndex: Int,
        to destinationIndex: Int
    ) async throws {
        guard sourceIndex != destinationIndex else { return }
        await awaitPendingDrawingWrites()

        guard let docIndex = documents.firstIndex(where: { $0.id == documentID }),
              documents[docIndex].kind == .pdf,
              let pdfURL = pdfURL(for: documents[docIndex]),
              fileManager.fileExists(atPath: pdfURL.path) else {
            throw PDFPageMutationError.missingPDFFile
        }

        var pageIDs = ensurePDFPageIDs(for: documentID)
        guard sourceIndex >= 0, sourceIndex < pageIDs.count,
              destinationIndex >= 0, destinationIndex < pageIDs.count else {
            throw PDFPageMutationError.invalidPageIndex
        }

        try await Task.detached(priority: .userInitiated) {
            guard let pdfDoc = PDFDocument(url: pdfURL),
                  sourceIndex < pdfDoc.pageCount,
                  destinationIndex < pdfDoc.pageCount,
                  let page = pdfDoc.page(at: sourceIndex) else {
                throw PDFPageMutationError.unreadablePDF
            }

            pdfDoc.removePage(at: sourceIndex)
            pdfDoc.insert(page, at: destinationIndex)
            try PDFPageMutationService.writePDFDocumentAtomically(pdfDoc, to: pdfURL)
        }.value

        guard let freshIdx = documents.firstIndex(where: { $0.id == documentID }) else { return }
        let movedID = pageIDs.remove(at: sourceIndex)
        pageIDs.insert(movedID, at: destinationIndex)

        documents[freshIdx].pdfPageIDs = pageIDs
        documents[freshIdx].pdfRevision &+= 1
        documents[freshIdx].updatedAt = Date()
        persistPDFPageMetadata(pageIDs: pageIDs, for: documentID)
        saveIndex()

        if sourceIndex == 0 || destinationIndex == 0 {
            refreshThumbnailNow(for: documentID, bumpVersion: true)
        }
    }

    // MARK: - Page Image Attachments Persistence

    nonisolated static func readPageImages(at metadataURL: URL) -> [PageImageAttachment] {
        guard FileManager.default.fileExists(atPath: metadataURL.path),
              let data = try? Data(contentsOf: metadataURL),
              let decoded = try? JSONDecoder().decode([PageImageAttachment].self, from: data) else {
            return []
        }
        return decoded
    }

    /// Normalizes orientation and saves an inserted/scanned image to disk off the Main Thread.
    func savePageImageAsset(
        _ image: UIImage,
        documentID: UUID
    ) async -> (fileName: String, pixelSize: CGSize)? {
        let imagesDir = imagesDirectoryURL(for: documentID)
        let fileName = "img_\(UUID().uuidString).jpg"
        let destinationURL = imagesDir.appendingPathComponent(fileName)

        return await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: imagesDir, withIntermediateDirectories: true)

                // Normalize image orientation and cap extreme resolutions (e.g. > 2600px) to keep memory snappy
                let maxDimension: CGFloat = 2600
                let rawSize = image.size
                let scaleFactor: CGFloat
                if max(rawSize.width, rawSize.height) > maxDimension {
                    scaleFactor = maxDimension / max(rawSize.width, rawSize.height)
                } else {
                    scaleFactor = 1.0
                }
                let targetSize = CGSize(
                    width: max((rawSize.width * scaleFactor).rounded(), 1),
                    height: max((rawSize.height * scaleFactor).rounded(), 1)
                )

                let format = UIGraphicsImageRendererFormat()
                format.scale = 1.0
                format.opaque = false
                let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
                let normalized = renderer.image { _ in
                    image.draw(in: CGRect(origin: .zero, size: targetSize))
                }

                guard let data = normalized.jpegData(compressionQuality: 0.90) ?? normalized.pngData() else {
                    return nil
                }
                try data.write(to: destinationURL, options: [.atomic])
                return (fileName, targetSize)
            } catch {
                return nil
            }
        }.value
    }

    func savePageImagesMetadata(
        _ attachments: [PageImageAttachment],
        to metadataURL: URL,
        documentID: UUID
    ) {
        let dir = metadataURL.deletingLastPathComponent()
        let encodedData = attachments.isEmpty ? nil : (try? encoder.encode(attachments))
        let isEmpty = attachments.isEmpty

        Self.drawingWriteQueue.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if isEmpty {
                if fm.fileExists(atPath: metadataURL.path) {
                    try? fm.removeItem(at: metadataURL)
                }
            } else if let encodedData {
                try? encodedData.write(to: metadataURL, options: [.atomic])
            }
        }

        if let doc = document(for: documentID) {
            let affectsFirstPage: Bool
            switch doc.kind {
            case .notebook:
                if let firstID = doc.pages.first?.id {
                    affectsFirstPage = metadataURL == notebookImagesMetadataURL(documentID: documentID, pageID: firstID)
                } else {
                    affectsFirstPage = false
                }
            case .pdf:
                if let firstID = doc.pdfPageIDs.first {
                    affectsFirstPage = metadataURL == pdfImagesMetadataURL(documentID: documentID, pageID: firstID)
                } else {
                    affectsFirstPage = metadataURL == legacyPDFImagesMetadataURL(documentID: documentID, pageIndex: 0)
                }
            }
            if affectsFirstPage {
                scheduleThumbnailRefresh(for: documentID, delay: 1.0, bumpVersion: false)
            }
        }
    }

    func deletePageImageAsset(fileName: String, documentID: UUID) {
        let url = imageFileURL(documentID: documentID, fileName: fileName)
        if fileManager.fileExists(atPath: url.path) {
            try? fileManager.removeItem(at: url)
        }
    }
}
