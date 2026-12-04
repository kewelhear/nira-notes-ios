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

    fileprivate weak var containerView: NiraPDFPageContainerView?

    func goToPage(_ index: Int) {
        containerView?.loadPage(at: index, resetZoom: true)
    }

    func nextPage() {
        goToPage(min(currentPageIndex + 1, max(pageCount - 1, 0)))
    }

    func previousPage() {
        goToPage(max(currentPageIndex - 1, 0))
    }

    func undo() {
        containerView?.requestFocus()
        containerView?.canvasView.undoManager?.undo()
        containerView?.persistCurrentDrawingNow()
        refreshUndoState()
    }

    func redo() {
        containerView?.requestFocus()
        containerView?.canvasView.undoManager?.redo()
        containerView?.persistCurrentDrawingNow()
        refreshUndoState()
    }

    func clearCurrentPage() {
        guard let canvasView = containerView?.canvasView else { return }
        guard !canvasView.drawing.strokes.isEmpty else { return }
        canvasView.drawing = PKDrawing()
        containerView?.persistCurrentDrawingNow()
        refreshUndoState()
    }

    func resetZoom() {
        containerView?.fitPageToViewport(animated: true)
    }

    func requestFocus() {
        containerView?.requestFocus()
    }

    func saveAll() {
        containerView?.persistCurrentDrawingNow()
    }

    func captureViewportSnapshot() -> UIImage? {
        guard let containerView else { return nil }
        return PageSnapshotRenderer.captureView(containerView)
    }

    func refreshUndoState() {
        guard let containerView else {
            canUndo = false
            canRedo = false
            return
        }
        let undoManager = containerView.canvasView.undoManager
        canUndo = undoManager?.canUndo ?? false
        canRedo = undoManager?.canRedo ?? false
        containerView.toolPickerManager?.updateUndoState(
            for: containerView.paneSlot,
            canUndo: canUndo,
            canRedo: canRedo
        )
    }
}

/// High-resolution vector PDF background rendered asynchronously via `CATiledLayer`.
/// Keeps PDF text and curves razor-sharp from 1x to 5x zoom without flickering.
final class TiledPDFPageUIView: UIView {
    override class var layerClass: AnyClass {
        CATiledLayer.self
    }

    private let renderLock = NSLock()
    private var pdfPage: PDFPage?
    private var visualPageSize: CGSize = .zero
    private var baseCanvasSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureView()
    }

    private func configureView() {
        isUserInteractionEnabled = false
        backgroundColor = .white
        isOpaque = true

        if let tiledLayer = layer as? CATiledLayer {
            tiledLayer.levelsOfDetail = 4
            tiledLayer.levelsOfDetailBias = 4
            tiledLayer.tileSize = CGSize(width: 512, height: 512)
        }

        layer.anchorPoint = .zero
        layer.position = .zero
        layer.borderColor = UIColor.separator.withAlphaComponent(0.45).cgColor
        layer.borderWidth = 0.5
    }

    func setPage(_ page: PDFPage?, canvasSize: CGSize) {
        renderLock.lock()
        self.pdfPage = page
        self.visualPageSize = page.map { PDFPageGeometry.visualSize(for: $0) } ?? canvasSize
        self.baseCanvasSize = canvasSize
        renderLock.unlock()

        transform = .identity
        bounds = CGRect(origin: .zero, size: canvasSize)
        layer.position = .zero
        layer.contents = nil
        layer.setNeedsDisplay()
    }

    // Empty override ensures CoreAnimation invokes `draw(_:in:)` on CATiledLayer
    override func draw(_ rect: CGRect) {}

    override func draw(_ layer: CALayer, in ctx: CGContext) {
        renderLock.lock()
        let page = pdfPage
        let visualSize = visualPageSize
        let canvasSize = baseCanvasSize
        renderLock.unlock()

        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(ctx.boundingBoxOfClipPath)

        guard let page,
              visualSize.width > 0,
              visualSize.height > 0,
              canvasSize.width > 0,
              canvasSize.height > 0 else {
            return
        }

        let scaleX = canvasSize.width / visualSize.width
        let scaleY = canvasSize.height / visualSize.height

        renderLock.lock()
        ctx.saveGState()
        ctx.translateBy(x: 0, y: canvasSize.height)
        ctx.scaleBy(x: scaleX, y: -scaleY)
        page.draw(with: .cropBox, to: ctx)
        ctx.restoreGState()
        renderLock.unlock()
    }
}

/// Native `PKCanvasView`-based PDF page editor (`UIScrollView` zoom owned directly by `PKCanvasView`).
/// PencilKit natively renders all strokes at razor-sharp Retina vector resolution at every zoom level (up to 5x)
/// while `TiledPDFPageUIView` renders crisp vector PDF content underneath at `subviews[0]`.
final class NiraPDFPageContainerView: UIView, PKCanvasViewDelegate {
    let canvasView = PKCanvasView()
    let pdfPageView = TiledPDFPageUIView()

    weak var toolPickerManager: WorkspaceToolPickerManager?
    weak var controller: PDFEditorController?
    weak var store: LibraryStore?
    var paneSlot: EditorPaneSlot = .primary

    private(set) var loadedDocumentID: UUID?
    private(set) var loadedPageIndex: Int?

    private var pdfDocument: PDFDocument?
    private var baseCanvasSize: CGSize = PageOrientation.portrait.pageSize
    private var isLoadingPage = false
    private var isUpdatingFromCanvas = false
    private var hasAppliedInitialFit = false
    private var lastBoundsSize: CGSize = .zero
    private var pendingSaveWorkItem: DispatchWorkItem?
    private var pencilDoubleTapCoordinator: PencilDoubleTapCoordinator?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    private func setupViews() {
        backgroundColor = UIColor.systemGroupedBackground

        canvasView.translatesAutoresizingMaskIntoConstraints = false
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        // Always force .light so black and dark inks render in true colors regardless of iPadOS Dark Mode
        canvasView.overrideUserInterfaceStyle = .light
        canvasView.alwaysBounceVertical = true
        canvasView.alwaysBounceHorizontal = true
        canvasView.minimumZoomScale = 1.0
        canvasView.maximumZoomScale = 5.0
        canvasView.bouncesZoom = true
        canvasView.showsVerticalScrollIndicator = true
        canvasView.showsHorizontalScrollIndicator = true
        canvasView.delegate = self

        let focusRecognizer = PassiveFocusGestureRecognizer { [weak self] in
            self?.requestFocus()
        }
        canvasView.addGestureRecognizer(focusRecognizer)

        // Apple Pencil body double-tap toggles between active pen and eraser
        let coordinator = PencilDoubleTapCoordinator { [weak self] in
            self?.toolPickerManager?.handlePencilDoubleTap()
        }
        self.pencilDoubleTapCoordinator = coordinator
        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = coordinator
        canvasView.addInteraction(pencilInteraction)

        addSubview(canvasView)
        NSLayoutConstraint.activate([
            canvasView.topAnchor.constraint(equalTo: topAnchor),
            canvasView.leadingAnchor.constraint(equalTo: leadingAnchor),
            canvasView.trailingAnchor.constraint(equalTo: trailingAnchor),
            canvasView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        canvasView.insertSubview(pdfPageView, at: 0)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let manager = self.toolPickerManager else { return }
            manager.registerCanvas(self.canvasView, widthScale: 1.0)
            if manager.activePane == self.paneSlot {
                manager.focus(canvas: self.canvasView, in: self.paneSlot)
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }

        if !hasAppliedInitialFit {
            hasAppliedInitialFit = true
            lastBoundsSize = bounds.size
            fitPageToViewport(animated: false)
        } else if lastBoundsSize != bounds.size {
            lastBoundsSize = bounds.size
            updateZoomLimitsForViewport()
            syncPDFBackgroundTransform()
            updateContentInsets()
        } else {
            syncPDFBackgroundTransform()
            updateContentInsets()
        }
    }

    func requestFocus() {
        toolPickerManager?.focus(canvas: canvasView, in: paneSlot)
    }

    func setPencilOnly(_ pencilOnly: Bool) {
        let targetPolicy: PKCanvasViewDrawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        if canvasView.drawingPolicy != targetPolicy {
            canvasView.drawingPolicy = targetPolicy
        }
    }

    func loadDocument(documentID: UUID, pdfURL: URL, initialPageIndex: Int) {
        guard loadedDocumentID != documentID else { return }

        persistCurrentDrawingNow()

        loadedDocumentID = documentID
        loadedPageIndex = nil
        hasAppliedInitialFit = false

        let doc = PDFDocument(url: pdfURL)
        pdfDocument = doc
        let total = max(doc?.pageCount ?? 1, 1)
        controller?.pageCount = total

        let clamped = min(max(initialPageIndex, 0), total - 1)
        loadPage(at: clamped, resetZoom: true)
    }

    func loadPage(at pageIndex: Int, resetZoom: Bool) {
        guard let pdfDocument,
              let documentID = loadedDocumentID,
              pageIndex >= 0,
              pageIndex < pdfDocument.pageCount,
              let page = pdfDocument.page(at: pageIndex) else {
            return
        }

        if loadedPageIndex == pageIndex { return }

        // Save outgoing page before switching
        persistCurrentDrawingNow()

        loadedPageIndex = pageIndex
        controller?.currentPageIndex = pageIndex
        store?.updateLastViewedPage(documentID: documentID, pageIndex: pageIndex)

        let canvasSize = PDFPageGeometry.canonicalCanvasSize(for: page)
        baseCanvasSize = canvasSize

        isLoadingPage = true
        pdfPageView.setPage(page, canvasSize: canvasSize)
        canvasView.sendSubviewToBack(pdfPageView)

        let savedDrawing = store?.loadPDFAnnotation(documentID: documentID, pageIndex: pageIndex) ?? PKDrawing()
        canvasView.drawing = savedDrawing
        canvasView.undoManager?.removeAllActions()
        isLoadingPage = false

        canvasView.contentSize = CGSize(
            width: baseCanvasSize.width * canvasView.zoomScale,
            height: baseCanvasSize.height * canvasView.zoomScale
        )

        if resetZoom && bounds.width > 0 && bounds.height > 0 {
            fitPageToViewport(animated: false)
            canvasView.setContentOffset(
                CGPoint(x: -canvasView.contentInset.left, y: -canvasView.contentInset.top),
                animated: false
            )
        } else {
            syncPDFBackgroundTransform()
            updateContentInsets()
        }

        controller?.refreshUndoState()
    }

    func fitPageToViewport(animated: Bool) {
        guard bounds.width > 0, bounds.height > 0,
              baseCanvasSize.width > 0, baseCanvasSize.height > 0 else {
            return
        }

        let horizontalPadding: CGFloat = 24
        let verticalPadding: CGFloat = 24
        let availableWidth = max(bounds.width - horizontalPadding, 80)
        let availableHeight = max(bounds.height - verticalPadding, 80)

        let widthScale = availableWidth / baseCanvasSize.width
        let heightScale = availableHeight / baseCanvasSize.height
        let fitScale = min(widthScale, heightScale)

        // Allow zooming out to fit Split View panes while keeping minimumZoomScale <= 1.0 and maximumZoomScale = 5.0
        let minScale = min(max(fitScale, 0.35), 1.0)
        canvasView.minimumZoomScale = minScale
        canvasView.maximumZoomScale = 5.0

        // Prefer fitting width cleanly when portrait/readable, capped cleanly between minScale and 1.35
        let preferredScale = min(max(widthScale, minScale), max(fitScale, 1.0))
        canvasView.setZoomScale(preferredScale, animated: animated)
        canvasView.contentSize = CGSize(
            width: baseCanvasSize.width * canvasView.zoomScale,
            height: baseCanvasSize.height * canvasView.zoomScale
        )

        syncPDFBackgroundTransform()
        updateContentInsets()
    }

    private func updateZoomLimitsForViewport() {
        guard bounds.width > 0, bounds.height > 0,
              baseCanvasSize.width > 0, baseCanvasSize.height > 0 else {
            return
        }
        let availableWidth = max(bounds.width - 24, 80)
        let availableHeight = max(bounds.height - 24, 80)
        let fitScale = min(availableWidth / baseCanvasSize.width, availableHeight / baseCanvasSize.height)
        canvasView.minimumZoomScale = min(max(fitScale, 0.35), 1.0)
        canvasView.maximumZoomScale = 5.0
    }

    private func syncPDFBackgroundTransform() {
        let scale = canvasView.zoomScale
        let targetTransform = CGAffineTransform(scaleX: scale, y: scale)
        if pdfPageView.transform != targetTransform {
            pdfPageView.transform = targetTransform
        }
        pdfPageView.layer.position = .zero
        canvasView.sendSubviewToBack(pdfPageView)
    }

    private func updateContentInsets() {
        let scaledWidth = baseCanvasSize.width * canvasView.zoomScale
        let scaledHeight = baseCanvasSize.height * canvasView.zoomScale

        let horizontalInset = max((bounds.width - scaledWidth) * 0.5, 12)
        let topInset = max((bounds.height - scaledHeight) * 0.5, 16)
        let bottomInset = max(topInset, 32)

        let newInsets = UIEdgeInsets(
            top: topInset,
            left: horizontalInset,
            bottom: bottomInset,
            right: horizontalInset
        )

        if canvasView.contentInset != newInsets {
            canvasView.contentInset = newInsets
        }
    }

    // MARK: - Debounced Safe Persistence

    func scheduleDebouncedSave() {
        pendingSaveWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.persistCurrentDrawingNow()
        }
        pendingSaveWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: workItem)
    }

    func persistCurrentDrawingNow() {
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        guard let documentID = loadedDocumentID,
              let pageIndex = loadedPageIndex else {
            return
        }
        isUpdatingFromCanvas = true
        store?.savePDFAnnotation(canvasView.drawing, documentID: documentID, pageIndex: pageIndex)
        isUpdatingFromCanvas = false
    }

    // MARK: - PKCanvasViewDelegate / UIScrollViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        requestFocus()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoadingPage, !isUpdatingFromCanvas else { return }
        controller?.refreshUndoState()
        scheduleDebouncedSave()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        syncPDFBackgroundTransform()
        updateContentInsets()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        syncPDFBackgroundTransform()
        updateContentInsets()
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

    func makeUIView(context: Context) -> NiraPDFPageContainerView {
        let container = NiraPDFPageContainerView()
        container.paneSlot = paneSlot
        container.toolPickerManager = toolPickerManager
        container.controller = controller
        container.store = store
        container.setPencilOnly(pencilOnlyMode)

        controller.containerView = container
        toolPickerManager.registerCanvas(container.canvasView, widthScale: 1.0)
        toolPickerManager.registerUndoRedoHandlers(
            for: paneSlot,
            undo: { [weak controller] in controller?.undo() },
            redo: { [weak controller] in controller?.redo() }
        )

        container.loadDocument(
            documentID: documentID,
            pdfURL: pdfURL,
            initialPageIndex: initialPageIndex
        )
        return container
    }

    func updateUIView(_ uiView: NiraPDFPageContainerView, context: Context) {
        controller.containerView = uiView
        uiView.paneSlot = paneSlot
        uiView.toolPickerManager = toolPickerManager
        uiView.controller = controller
        uiView.store = store
        uiView.setPencilOnly(pencilOnlyMode)

        toolPickerManager.registerUndoRedoHandlers(
            for: paneSlot,
            undo: { [weak controller] in controller?.undo() },
            redo: { [weak controller] in controller?.redo() }
        )

        // NEVER overwrite active canvasView.drawing on SwiftUI updates unless the document actually changed
        if uiView.loadedDocumentID != documentID {
            uiView.loadDocument(
                documentID: documentID,
                pdfURL: pdfURL,
                initialPageIndex: initialPageIndex
            )
        }
    }

    static func dismantleUIView(_ uiView: NiraPDFPageContainerView, coordinator: ()) {
        uiView.persistCurrentDrawingNow()
        uiView.toolPickerManager?.unregisterCanvas(uiView.canvasView)
    }
}
