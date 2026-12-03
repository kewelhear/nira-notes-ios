import Observation
import PDFKit
import PencilKit
import SwiftUI
import UIKit

@MainActor
@Observable
final class PDFEditorController {
    var currentPageIndex: Int = 0
    var pageCount: Int = 1
    var canUndo: Bool = false
    var canRedo: Bool = false
    var isContinuousScroll: Bool = true

    fileprivate weak var coordinator: PDFAnnotationCoordinator?

    func goToPage(_ index: Int) {
        coordinator?.goToPage(index)
    }

    func nextPage() {
        goToPage(min(currentPageIndex + 1, max(pageCount - 1, 0)))
    }

    func previousPage() {
        goToPage(max(currentPageIndex - 1, 0))
    }

    func undo() {
        coordinator?.undoActiveCanvas()
    }

    func redo() {
        coordinator?.redoActiveCanvas()
    }

    func clearCurrentPage() {
        coordinator?.clearActiveCanvas()
    }

    func resetZoom() {
        coordinator?.resetZoom()
    }

    func toggleDisplayMode() {
        isContinuousScroll.toggle()
        coordinator?.applyDisplayMode(continuous: isContinuousScroll)
    }

    func saveAll() {
        coordinator?.saveAllActiveDrawings()
    }
}

@MainActor
final class PDFAnnotationCoordinator: NSObject, PDFPageOverlayViewProvider, PKCanvasViewDelegate {
    let documentID: UUID
    let store: LibraryStore
    let controller: PDFEditorController
    let toolPicker = PKToolPicker()

    weak var pdfView: PDFView?

    var pencilOnlyMode: Bool = false {
        didSet {
            if oldValue != pencilOnlyMode {
                applyDrawingPolicyToAllCanvases()
            }
        }
    }

    var isToolPickerVisible: Bool = true {
        didSet {
            if oldValue != isToolPickerVisible {
                updateToolPickerVisibility()
            }
        }
    }

    private var pageToCanvas: [PDFPage: PKCanvasView] = [:]
    private var canvasToPageIndex: [ObjectIdentifier: Int] = [:]
    private weak var activeCanvas: PKCanvasView?
    private var isApplyingLoadedDrawing = false
    private var pageChangedObserver: NSObjectProtocol?

    init(documentID: UUID, store: LibraryStore, controller: PDFEditorController) {
        self.documentID = documentID
        self.store = store
        self.controller = controller
        super.init()
    }

    func attach(to pdfView: PDFView, pdfURL: URL, initialPageIndex: Int) {
        self.pdfView = pdfView
        pdfView.pageOverlayViewProvider = self
        pdfView.isInMarkupMode = true
        pdfView.autoScales = true
        pdfView.displayDirection = .vertical
        pdfView.displayMode = controller.isContinuousScroll ? .singlePageContinuous : .singlePage
        pdfView.usePageViewController(false)
        pdfView.backgroundColor = UIColor.systemGroupedBackground

        if let pdfDocument = PDFDocument(url: pdfURL) {
            pdfView.document = pdfDocument
            controller.pageCount = max(pdfDocument.pageCount, 1)

            let clamped = min(max(initialPageIndex, 0), max(pdfDocument.pageCount - 1, 0))
            if let initialPage = pdfDocument.page(at: clamped) {
                pdfView.go(to: initialPage)
                controller.currentPageIndex = clamped
            }
        }

        pageChangedObserver = NotificationCenter.default.addObserver(
            forName: .PDFViewPageChanged,
            object: pdfView,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handlePageChanged()
            }
        }
    }

    func detach() {
        saveAllActiveDrawings()
        if let observer = pageChangedObserver {
            NotificationCenter.default.removeObserver(observer)
            pageChangedObserver = nil
        }
        for canvas in pageToCanvas.values {
            toolPicker.setVisible(false, forFirstResponder: canvas)
            toolPicker.removeObserver(canvas)
        }
        pageToCanvas.removeAll()
        canvasToPageIndex.removeAll()
        activeCanvas = nil
    }

    // MARK: - PDFPageOverlayViewProvider

    func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
        if let existing = pageToCanvas[page] {
            return existing
        }

        let pageIndex = view.document?.index(for: page) ?? 0
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.drawingPolicy = pencilOnlyMode ? .pencilOnly : .anyInput
        canvas.overrideUserInterfaceStyle = .light
        canvas.delegate = self

        isApplyingLoadedDrawing = true
        canvas.drawing = store.loadPDFAnnotation(documentID: documentID, pageIndex: pageIndex)
        canvas.undoManager?.removeAllActions()
        isApplyingLoadedDrawing = false

        pageToCanvas[page] = canvas
        canvasToPageIndex[ObjectIdentifier(canvas)] = pageIndex
        return canvas
    }

    func pdfView(_ pdfView: PDFView, willDisplayOverlayView overlayView: UIView, for page: PDFPage) {
        guard let canvas = overlayView as? PKCanvasView else { return }
        canvas.drawingPolicy = pencilOnlyMode ? .pencilOnly : .anyInput
        toolPicker.addObserver(canvas)
        canvas.tool = toolPicker.selectedTool

        if page == pdfView.currentPage || activeCanvas == nil {
            activateCanvas(canvas)
        }
    }

    func pdfView(_ pdfView: PDFView, willEndDisplayingOverlayView overlayView: UIView, for page: PDFPage) {
        guard let canvas = overlayView as? PKCanvasView else { return }
        saveDrawing(for: canvas)
        toolPicker.removeObserver(canvas)
        canvasToPageIndex.removeValue(forKey: ObjectIdentifier(canvas))
        pageToCanvas.removeValue(forKey: page)
        if activeCanvas === canvas {
            activeCanvas = nil
            refreshUndoState()
        }
    }

    // MARK: - PKCanvasViewDelegate

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isApplyingLoadedDrawing else { return }
        if activeCanvas !== canvasView {
            activeCanvas = canvasView
        }
        saveDrawing(for: canvasView)
        refreshUndoState()
    }

    // MARK: - Controller Actions

    func goToPage(_ index: Int) {
        guard let pdfView,
              let document = pdfView.document,
              index >= 0,
              index < document.pageCount,
              let targetPage = document.page(at: index) else {
            return
        }
        pdfView.go(to: targetPage)
        controller.currentPageIndex = index
        store.updateLastViewedPage(documentID: documentID, pageIndex: index)
        if let canvas = pageToCanvas[targetPage] {
            activateCanvas(canvas)
        }
    }

    func undoActiveCanvas() {
        currentFocusedCanvas()?.undoManager?.undo()
        if let canvas = currentFocusedCanvas() {
            saveDrawing(for: canvas)
        }
        refreshUndoState()
    }

    func redoActiveCanvas() {
        currentFocusedCanvas()?.undoManager?.redo()
        if let canvas = currentFocusedCanvas() {
            saveDrawing(for: canvas)
        }
        refreshUndoState()
    }

    func clearActiveCanvas() {
        guard let canvas = currentFocusedCanvas() else { return }
        canvas.drawing = PKDrawing()
        saveDrawing(for: canvas)
        refreshUndoState()
    }

    func resetZoom() {
        guard let pdfView else { return }
        pdfView.scaleFactor = pdfView.scaleFactorForSizeToFit
    }

    func applyDisplayMode(continuous: Bool) {
        pdfView?.displayMode = continuous ? .singlePageContinuous : .singlePage
    }

    func saveAllActiveDrawings() {
        for canvas in pageToCanvas.values {
            saveDrawing(for: canvas)
        }
    }

    // MARK: - Private Helpers

    private func handlePageChanged() {
        guard let pdfView,
              let currentPage = pdfView.currentPage,
              let document = pdfView.document else {
            return
        }

        let index = document.index(for: currentPage)
        if index != NSNotFound {
            controller.currentPageIndex = index
            store.updateLastViewedPage(documentID: documentID, pageIndex: index)
        }

        if let canvas = pageToCanvas[currentPage] {
            activateCanvas(canvas)
        }
    }

    private func currentFocusedCanvas() -> PKCanvasView? {
        if let currentPage = pdfView?.currentPage, let canvas = pageToCanvas[currentPage] {
            return canvas
        }
        return activeCanvas
    }

    private func activateCanvas(_ canvas: PKCanvasView) {
        activeCanvas = canvas
        updateToolPickerVisibility()
        refreshUndoState()
    }

    private func applyDrawingPolicyToAllCanvases() {
        let policy: PKCanvasViewDrawingPolicy = pencilOnlyMode ? .pencilOnly : .anyInput
        for canvas in pageToCanvas.values {
            canvas.drawingPolicy = policy
        }
    }

    private func updateToolPickerVisibility() {
        guard let target = currentFocusedCanvas(), target.window != nil else { return }
        toolPicker.setVisible(isToolPickerVisible, forFirstResponder: target)
        if isToolPickerVisible {
            if !target.isFirstResponder {
                target.becomeFirstResponder()
            }
        } else {
            if target.isFirstResponder {
                target.resignFirstResponder()
            }
        }
    }

    private func saveDrawing(for canvas: PKCanvasView) {
        guard let pageIndex = canvasToPageIndex[ObjectIdentifier(canvas)] else { return }
        store.savePDFAnnotation(canvas.drawing, documentID: documentID, pageIndex: pageIndex)
    }

    private func refreshUndoState() {
        guard let undoManager = currentFocusedCanvas()?.undoManager else {
            controller.canUndo = false
            controller.canRedo = false
            return
        }
        controller.canUndo = undoManager.canUndo
        controller.canRedo = undoManager.canRedo
    }
}

struct PDFAnnotationCanvasView: UIViewRepresentable {
    let documentID: UUID
    let pdfURL: URL
    let initialPageIndex: Int
    let pencilOnlyMode: Bool
    let isToolPickerVisible: Bool
    let store: LibraryStore
    let controller: PDFEditorController

    func makeCoordinator() -> PDFAnnotationCoordinator {
        let coordinator = PDFAnnotationCoordinator(
            documentID: documentID,
            store: store,
            controller: controller
        )
        controller.coordinator = coordinator
        return coordinator
    }

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        context.coordinator.pencilOnlyMode = pencilOnlyMode
        context.coordinator.isToolPickerVisible = isToolPickerVisible
        context.coordinator.attach(
            to: pdfView,
            pdfURL: pdfURL,
            initialPageIndex: initialPageIndex
        )
        return pdfView
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        context.coordinator.pencilOnlyMode = pencilOnlyMode
        context.coordinator.isToolPickerVisible = isToolPickerVisible
    }

    static func dismantleUIView(_ uiView: PDFView, coordinator: PDFAnnotationCoordinator) {
        coordinator.detach()
    }
}
