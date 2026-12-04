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

    func requestFocus() {
        coordinator?.requestFocus()
    }

    func toggleDisplayMode() {
        isContinuousScroll.toggle()
        coordinator?.applyDisplayMode(continuous: isContinuousScroll)
    }

    func saveAll() {
        coordinator?.saveAllActiveDrawings()
    }

    func captureViewportSnapshot() -> UIImage? {
        guard let pdfView = coordinator?.pdfView else { return nil }
        return PageSnapshotRenderer.captureView(pdfView)
    }
}

@MainActor
final class PDFAnnotationCoordinator: NSObject, @preconcurrency PDFPageOverlayViewProvider, PKCanvasViewDelegate {
    let documentID: UUID
    let store: LibraryStore
    let controller: PDFEditorController
    let toolPickerManager: WorkspaceToolPickerManager
    var paneSlot: EditorPaneSlot

    weak var pdfView: PDFView?

    var pencilOnlyMode: Bool = false {
        didSet {
            if oldValue != pencilOnlyMode {
                applyDrawingPolicyToAllCanvases()
            }
        }
    }

    private var pageToCanvas: [PDFPage: PKCanvasView] = [:]
    private var canvasToPageIndex: [ObjectIdentifier: Int] = [:]
    private weak var activeCanvas: PKCanvasView?
    private var isApplyingLoadedDrawing = false
    private var pageChangedObserver: NSObjectProtocol?
    private var scaleChangedObserver: NSObjectProtocol?
    private var pencilDoubleTapCoordinator: PencilDoubleTapCoordinator?

    init(
        documentID: UUID,
        store: LibraryStore,
        controller: PDFEditorController,
        paneSlot: EditorPaneSlot,
        toolPickerManager: WorkspaceToolPickerManager
    ) {
        self.documentID = documentID
        self.store = store
        self.controller = controller
        self.paneSlot = paneSlot
        self.toolPickerManager = toolPickerManager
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

        let focusRecognizer = PassiveFocusGestureRecognizer { [weak self] in
            self?.requestFocus()
        }
        pdfView.addGestureRecognizer(focusRecognizer)

        // Apple Pencil double-tap switches between active pen and eraser
        let pencilCoordinator = PencilDoubleTapCoordinator { [weak self] in
            self?.toolPickerManager.handlePencilDoubleTap()
        }
        self.pencilDoubleTapCoordinator = pencilCoordinator
        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = pencilCoordinator
        pdfView.addInteraction(pencilInteraction)

        toolPickerManager.registerUndoRedoHandlers(
            for: paneSlot,
            undo: { [weak self] in self?.undoActiveCanvas() },
            redo: { [weak self] in self?.redoActiveCanvas() }
        )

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

        scaleChangedObserver = NotificationCenter.default.addObserver(
            forName: .PDFViewScaleChanged,
            object: pdfView,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateAllCanvasSharpnessScales()
            }
        }
    }

    func detach() {
        saveAllActiveDrawings()
        if let observer = pageChangedObserver {
            NotificationCenter.default.removeObserver(observer)
            pageChangedObserver = nil
        }
        if let observer = scaleChangedObserver {
            NotificationCenter.default.removeObserver(observer)
            scaleChangedObserver = nil
        }
        for canvas in pageToCanvas.values {
            toolPickerManager.unregisterCanvas(canvas)
        }
        pageToCanvas.removeAll()
        canvasToPageIndex.removeAll()
        activeCanvas = nil
    }

    func requestFocus() {
        if let target = currentFocusedCanvas() {
            activeCanvas = target
            toolPickerManager.focus(canvas: target, in: paneSlot)
            refreshUndoState()
        } else {
            toolPickerManager.activePane = paneSlot
        }
    }

    // MARK: - PDFPageOverlayViewProvider

    func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
        if let existing = pageToCanvas[page] {
            let widthScale = normalizedWidthScale(for: page, in: view)
            toolPickerManager.updateWidthScale(widthScale, for: existing)
            applySharpnessScale(to: existing, in: view)
            return existing
        }

        let pageIndex = view.document?.index(for: page) ?? 0
        let widthScale = normalizedWidthScale(for: page, in: view)

        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.drawingPolicy = pencilOnlyMode ? .pencilOnly : .anyInput
        // Always force .light so black and dark inks render in true colors regardless of iPadOS Dark Mode
        canvas.overrideUserInterfaceStyle = .light
        canvas.delegate = self
        canvas.tool = toolPickerManager.pkTool(forWidthScale: widthScale)

        applySharpnessScale(to: canvas, in: view)

        let focusRecognizer = PassiveFocusGestureRecognizer { [weak self, weak canvas] in
            guard let self, let canvas else { return }
            self.activeCanvas = canvas
            self.toolPickerManager.focus(canvas: canvas, in: self.paneSlot)
            self.refreshUndoState()
        }
        canvas.addGestureRecognizer(focusRecognizer)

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
        let widthScale = normalizedWidthScale(for: page, in: pdfView)

        canvas.overrideUserInterfaceStyle = .light
        canvas.drawingPolicy = pencilOnlyMode ? .pencilOnly : .anyInput
        toolPickerManager.registerCanvas(canvas, widthScale: widthScale)
        applySharpnessScale(to: canvas, in: pdfView)

        // Re-apply after layout pass once PencilKit installs internal PKTiledView subviews & sublayers
        DispatchQueue.main.async { [weak self, weak canvas, weak pdfView] in
            guard let self, let canvas, let pdfView else { return }
            let updatedWidthScale = self.normalizedWidthScale(for: page, in: pdfView)
            self.toolPickerManager.updateWidthScale(updatedWidthScale, for: canvas)
            self.applySharpnessScale(to: canvas, in: pdfView)
        }

        if page == pdfView.currentPage || activeCanvas == nil {
            activeCanvas = canvas
            refreshUndoState()
            if toolPickerManager.activePane == paneSlot {
                toolPickerManager.focus(canvas: canvas, in: paneSlot)
            }
        }
    }

    func pdfView(_ pdfView: PDFView, willEndDisplayingOverlayView overlayView: UIView, for page: PDFPage) {
        guard let canvas = overlayView as? PKCanvasView else { return }
        saveDrawing(for: canvas)
        toolPickerManager.unregisterCanvas(canvas)
        canvasToPageIndex.removeValue(forKey: ObjectIdentifier(canvas))
        pageToCanvas.removeValue(forKey: page)
        if activeCanvas === canvas {
            activeCanvas = nil
            refreshUndoState()
        }
    }

    // MARK: - PKCanvasViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        activeCanvas = canvasView
        if let pdfView {
            applySharpnessScale(to: canvasView, in: pdfView)
        }
        toolPickerManager.focus(canvas: canvasView, in: paneSlot)
        refreshUndoState()
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        if let pdfView {
            applySharpnessScale(to: canvasView, in: pdfView)
        }
    }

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
            activeCanvas = canvas
            applySharpnessScale(to: canvas, in: pdfView)
            refreshUndoState()
            if toolPickerManager.activePane == paneSlot {
                toolPickerManager.focus(canvas: canvas, in: paneSlot)
            }
        }
    }

    func undoActiveCanvas() {
        requestFocus()
        currentFocusedCanvas()?.undoManager?.undo()
        if let canvas = currentFocusedCanvas() {
            saveDrawing(for: canvas)
        }
        refreshUndoState()
    }

    func redoActiveCanvas() {
        requestFocus()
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
        updateAllCanvasSharpnessScales()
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
            activeCanvas = canvas
            let widthScale = normalizedWidthScale(for: currentPage, in: pdfView)
            toolPickerManager.updateWidthScale(widthScale, for: canvas)
            applySharpnessScale(to: canvas, in: pdfView)
            refreshUndoState()
            if toolPickerManager.activePane == paneSlot {
                toolPickerManager.focus(canvas: canvas, in: paneSlot)
            }
        }
    }

    private func updateAllCanvasSharpnessScales() {
        guard let pdfView else { return }
        for (page, canvas) in pageToCanvas {
            let widthScale = normalizedWidthScale(for: page, in: pdfView)
            toolPickerManager.updateWidthScale(widthScale, for: canvas)
            applySharpnessScale(to: canvas, in: pdfView)
        }
    }

    private func applySharpnessScale(to canvas: PKCanvasView, in pdfView: PDFView) {
        let screenScale = pdfView.window?.screen.scale ?? UIScreen.main.scale
        let targetScale = min(max(pdfView.scaleFactor * screenScale, screenScale * 2.0), 6.0)
        CanvasSharpnessHelper.applyHighResolutionScale(to: canvas, targetScale: targetScale)
    }

    /// Normalizes pen stroke width against the PDF page's display fit scale and A4 reference width (595 pt)
    /// so thin widths (e.g. 1.5 pt) look genuinely fine and sharp even on small-dimension zoomed PDFs.
    private func normalizedWidthScale(for page: PDFPage, in pdfView: PDFView) -> CGFloat {
        let cropBox = page.bounds(for: .cropBox)
        let rotation = ((page.rotation % 360) + 360) % 360
        let visualWidth = (rotation == 90 || rotation == 270) ? cropBox.height : cropBox.width
        let a4ReferenceWidth: CGFloat = 595.0

        let fitScale = pdfView.scaleFactorForSizeToFit
        if fitScale > 0.05 {
            // Compensate directly for PDFView's baseline screen enlargement while respecting A4 proportions
            let invFit = 1.0 / fitScale
            let a4Adjusted = (visualWidth / a4ReferenceWidth) / max(fitScale * 0.85, 1.0)
            return min(max(min(invFit, a4Adjusted), 0.22), 2.0)
        }

        let fallbackRatio = visualWidth / a4ReferenceWidth
        return min(max(fallbackRatio, 0.22), 2.0)
    }

    private func currentFocusedCanvas() -> PKCanvasView? {
        if let currentPage = pdfView?.currentPage, let canvas = pageToCanvas[currentPage] {
            return canvas
        }
        return activeCanvas
    }

    private func applyDrawingPolicyToAllCanvases() {
        let policy: PKCanvasViewDrawingPolicy = pencilOnlyMode ? .pencilOnly : .anyInput
        for canvas in pageToCanvas.values {
            canvas.drawingPolicy = policy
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
            toolPickerManager.updateUndoState(for: paneSlot, canUndo: false, canRedo: false)
            return
        }
        controller.canUndo = undoManager.canUndo
        controller.canRedo = undoManager.canRedo
        toolPickerManager.updateUndoState(
            for: paneSlot,
            canUndo: controller.canUndo,
            canRedo: controller.canRedo
        )
    }
}

struct PDFAnnotationCanvasView: UIViewRepresentable {
    let documentID: UUID
    let pdfURL: URL
    let initialPageIndex: Int
    let pencilOnlyMode: Bool
    let paneSlot: EditorPaneSlot
    let toolPickerManager: WorkspaceToolPickerManager
    let store: LibraryStore
    let controller: PDFEditorController

    func makeCoordinator() -> PDFAnnotationCoordinator {
        let coordinator = PDFAnnotationCoordinator(
            documentID: documentID,
            store: store,
            controller: controller,
            paneSlot: paneSlot,
            toolPickerManager: toolPickerManager
        )
        controller.coordinator = coordinator
        return coordinator
    }

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        context.coordinator.pencilOnlyMode = pencilOnlyMode
        context.coordinator.paneSlot = paneSlot
        context.coordinator.attach(
            to: pdfView,
            pdfURL: pdfURL,
            initialPageIndex: initialPageIndex
        )
        return pdfView
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        context.coordinator.pencilOnlyMode = pencilOnlyMode
        context.coordinator.paneSlot = paneSlot
    }

    static func dismantleUIView(_ uiView: PDFView, coordinator: PDFAnnotationCoordinator) {
        coordinator.detach()
    }
}
