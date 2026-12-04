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

    @ObservationIgnored fileprivate weak var containerView: NiraPDFPageContainerView?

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
        containerView?.markDirtyAndPersistNow()
        refreshUndoState()
    }

    func redo() {
        containerView?.requestFocus()
        containerView?.canvasView.undoManager?.redo()
        containerView?.markDirtyAndPersistNow()
        refreshUndoState()
    }

    func clearCurrentPage() {
        guard let canvasView = containerView?.canvasView else { return }
        guard !canvasView.drawing.strokes.isEmpty else { return }
        canvasView.drawing = PKDrawing()
        containerView?.markDirtyAndPersistNow()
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

    func insertImages(_ images: [UIImage]) {
        containerView?.insertImages(images)
    }

    func captureViewportSnapshot() -> UIImage? {
        guard let containerView else { return nil }
        return PageSnapshotRenderer.captureView(containerView)
    }

    func syncPageStateAsync(pageIndex: Int, pageCount: Int) {
        let clampedCount = max(pageCount, 1)
        let clampedIndex = min(max(pageIndex, 0), clampedCount - 1)
        guard currentPageIndex != clampedIndex || self.pageCount != clampedCount else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.pageCount != clampedCount {
                self.pageCount = clampedCount
            }
            if self.currentPageIndex != clampedIndex {
                self.currentPageIndex = clampedIndex
            }
        }
    }

    func refreshUndoState() {
        let undoManager = containerView?.canvasView.undoManager
        let newCanUndo = undoManager?.canUndo ?? false
        let newCanRedo = undoManager?.canRedo ?? false
        let manager = containerView?.toolPickerManager
        let slot = containerView?.paneSlot

        if canUndo != newCanUndo || canRedo != newCanRedo {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.canUndo != newCanUndo {
                    self.canUndo = newCanUndo
                }
                if self.canRedo != newCanRedo {
                    self.canRedo = newCanRedo
                }
            }
        }

        if let manager, let slot {
            manager.updateUndoState(for: slot, canUndo: newCanUndo, canRedo: newCanRedo)
        }
    }
}

/// High-resolution vector PDF background rendered asynchronously via `CATiledLayer`.
/// Keeps PDF text and curves razor-sharp from 1x to 5x zoom without flickering or blocking the Main Thread.
final class TiledPDFPageUIView: UIView {
    override class var layerClass: AnyClass {
        CATiledLayer.self
    }

    /// Protects only lightweight state reads/writes; never held during CoreGraphics drawing
    /// so Main Thread `setPage` never waits for background `CATiledLayer` tiles.
    private let stateLock = NSLock()
    /// Serializes `PDFPage.draw` across background `CATiledLayer` threads only.
    private let drawLock = NSLock()

    private var pdfDocument: PDFDocument?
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

    func setPage(_ page: PDFPage?, document: PDFDocument?, canvasSize: CGSize) {
        guard canvasSize.width > 0, canvasSize.height > 0 else { return }
        let visualSize = page.map { PDFPageGeometry.visualSize(for: $0) } ?? canvasSize

        stateLock.lock()
        self.pdfDocument = document
        self.pdfPage = page
        self.visualPageSize = visualSize
        self.baseCanvasSize = canvasSize
        stateLock.unlock()

        transform = .identity
        bounds = CGRect(origin: .zero, size: canvasSize)
        if layer.position != .zero {
            layer.position = .zero
        }
        layer.contents = nil
        layer.setNeedsDisplay()
    }

    // Empty override ensures CoreAnimation invokes `draw(_:in:)` on CATiledLayer
    override func draw(_ rect: CGRect) {}

    override func draw(_ layer: CALayer, in ctx: CGContext) {
        stateLock.lock()
        let document = pdfDocument
        let page = pdfPage
        let visualSize = visualPageSize
        let canvasSize = baseCanvasSize
        stateLock.unlock()

        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(ctx.boundingBoxOfClipPath)

        guard document != nil,
              let page,
              visualSize.width > 0,
              visualSize.height > 0,
              canvasSize.width > 0,
              canvasSize.height > 0 else {
            return
        }

        let scaleX = canvasSize.width / visualSize.width
        let scaleY = canvasSize.height / visualSize.height

        drawLock.lock()
        ctx.saveGState()
        ctx.translateBy(x: 0, y: canvasSize.height)
        ctx.scaleBy(x: scaleX, y: -scaleY)
        page.draw(with: .cropBox, to: ctx)
        ctx.restoreGState()
        drawLock.unlock()
    }
}

/// Native `PKCanvasView`-based PDF page editor (`UIScrollView` zoom owned directly by `PKCanvasView`).
/// PencilKit natively renders all strokes at razor-sharp Retina vector resolution at every zoom level (up to 5x)
/// while `TiledPDFPageUIView` renders crisp vector PDF content underneath at `subviews[0]`.
final class NiraPDFPageContainerView: UIView, PKCanvasViewDelegate {
    let canvasView = PKCanvasView()
    let pdfPageView = TiledPDFPageUIView()
    let imageLayerController = PageImageLayerController()
    let shapeSnapCoordinator = DrawHoldShapeCoordinator()
    let laserOverlayController = LaserPointerOverlayController()
    private let loadingIndicator = UIActivityIndicatorView(style: .large)

    weak var toolPickerManager: WorkspaceToolPickerManager? {
        didSet {
            shapeSnapCoordinator.updateToolPickerManager(toolPickerManager)
        }
    }
    weak var controller: PDFEditorController?
    weak var store: LibraryStore?
    var paneSlot: EditorPaneSlot = .primary

    private(set) var loadedDocumentID: UUID?
    private(set) var loadedPageIndex: Int?

    private var pdfDocument: PDFDocument?
    private var baseCanvasSize: CGSize = PageOrientation.portrait.pageSize
    private var isDocumentLoaded = false
    private var isLoadingPage = false
    private var isUpdatingFromCanvas = false
    private var hasUnsavedChanges = false
    private var hasAppliedInitialFit = false
    private var lastBoundsSize: CGSize = .zero
    private var lastAppliedBackgroundScale: CGFloat = -1
    private var pendingSaveWorkItem: DispatchWorkItem?
    private var loadDocumentTask: Task<Void, Never>?
    private var loadPageTask: Task<Void, Never>?
    private var pageLoadGeneration: Int = 0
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

        // Interactive placed/scanned images layer (between PDF vector background and PencilKit ink)
        imageLayerController.attach(to: self, canvasView: canvasView, above: pdfPageView)

        // Draw & Hold automatic shape snap (Line, Circle/Ellipse, Rectangle/Square, Triangle)
        shapeSnapCoordinator.attach(to: canvasView, toolPickerManager: toolPickerManager)
        laserOverlayController.attach(to: canvasView)

        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        loadingIndicator.hidesWhenStopped = true
        addSubview(loadingIndicator)
        NSLayoutConstraint.activate([
            loadingIndicator.centerXAnchor.constraint(equalTo: centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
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
        guard bounds.width > 0, bounds.height > 0, isDocumentLoaded else { return }

        if !hasAppliedInitialFit {
            hasAppliedInitialFit = true
            lastBoundsSize = bounds.size
            fitPageToViewport(animated: false)
        } else if abs(lastBoundsSize.width - bounds.width) > 0.5 || abs(lastBoundsSize.height - bounds.height) > 0.5 {
            lastBoundsSize = bounds.size
            updateZoomLimitsForViewport()
            syncPDFBackgroundTransform(force: false)
            updateContentInsets()
            imageLayerController.syncLayout()
        }
    }

    func cancelPendingWork() {
        loadDocumentTask?.cancel()
        loadDocumentTask = nil
        loadPageTask?.cancel()
        loadPageTask = nil
        imageLayerController.cancelPendingWork()
        shapeSnapCoordinator.clearPendingSnap()
    }

    func requestFocus() {
        toolPickerManager?.focus(canvas: canvasView, in: paneSlot)
    }

    func insertImages(_ images: [UIImage]) {
        imageLayerController.insertImages(images)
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
        cancelPendingWork()

        loadedDocumentID = documentID
        loadedPageIndex = nil
        pdfDocument = nil
        isDocumentLoaded = false
        hasUnsavedChanges = false
        hasAppliedInitialFit = false
        lastAppliedBackgroundScale = -1

        pdfPageView.isHidden = true
        loadingIndicator.startAnimating()

        // Parse PDFDocument off the Main Thread so large PDFs never cause a UI hang on open
        loadDocumentTask = Task { [weak self] in
            let loadedDoc: PDFDocument? = await Task.detached(priority: .userInitiated) {
                PDFDocument(url: pdfURL)
            }.value

            guard let self, !Task.isCancelled, self.loadedDocumentID == documentID else { return }

            self.loadingIndicator.stopAnimating()
            self.pdfDocument = loadedDoc
            self.isDocumentLoaded = true
            self.pdfPageView.isHidden = false

            let total = max(loadedDoc?.pageCount ?? 1, 1)
            let clamped = min(max(initialPageIndex, 0), total - 1)
            self.controller?.syncPageStateAsync(pageIndex: clamped, pageCount: total)
            self.loadPage(at: clamped, resetZoom: true)
        }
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
        loadPageTask?.cancel()
        shapeSnapCoordinator.clearPendingSnap()

        loadedPageIndex = pageIndex
        hasUnsavedChanges = false
        pageLoadGeneration += 1
        let expectedGeneration = pageLoadGeneration

        controller?.syncPageStateAsync(pageIndex: pageIndex, pageCount: pdfDocument.pageCount)
        if let store {
            DispatchQueue.main.async {
                store.updateLastViewedPage(documentID: documentID, pageIndex: pageIndex)
            }
        }

        let canvasSize = PDFPageGeometry.canonicalCanvasSize(for: page)
        baseCanvasSize = canvasSize
        lastAppliedBackgroundScale = -1

        isLoadingPage = true
        pdfPageView.setPage(page, document: pdfDocument, canvasSize: canvasSize)
        ensureBackgroundAtBack()
        canvasView.drawing = PKDrawing()
        canvasView.undoManager?.removeAllActions()
        isLoadingPage = false

        canvasView.contentSize = CGSize(
            width: baseCanvasSize.width * canvasView.zoomScale,
            height: baseCanvasSize.height * canvasView.zoomScale
        )

        if resetZoom && bounds.width > 0 && bounds.height > 0 {
            hasAppliedInitialFit = true
            lastBoundsSize = bounds.size
            fitPageToViewport(animated: false)
            canvasView.setContentOffset(
                CGPoint(x: -canvasView.contentInset.left, y: -canvasView.contentInset.top),
                animated: false
            )
        } else {
            syncPDFBackgroundTransform(force: true)
            updateContentInsets()
        }

        if let store {
            imageLayerController.loadPage(
                documentID: documentID,
                metadataURL: store.pdfImagesMetadataURL(documentID: documentID, pageIndex: pageIndex),
                imagesDirectoryURL: store.imagesDirectoryURL(for: documentID),
                pageCanvasSize: canvasSize,
                store: store
            )
        }

        controller?.refreshUndoState()

        // Load saved PencilKit annotation off the Main Thread so switching pages is instantaneous
        guard let annotationURL = store?.pdfAnnotationURL(documentID: documentID, pageIndex: pageIndex) else {
            return
        }

        loadPageTask = Task { [weak self] in
            let savedDrawing = await Task.detached(priority: .userInitiated) {
                LibraryStore.readDrawing(at: annotationURL)
            }.value

            guard let self,
                  !Task.isCancelled,
                  self.pageLoadGeneration == expectedGeneration,
                  self.loadedDocumentID == documentID,
                  self.loadedPageIndex == pageIndex else {
                return
            }

            // If user already started drawing before disk read returned, skip overwriting
            guard !self.hasUnsavedChanges else { return }

            self.isLoadingPage = true
            self.canvasView.drawing = savedDrawing
            self.canvasView.undoManager?.removeAllActions()
            self.isLoadingPage = false
            self.controller?.refreshUndoState()
        }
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
        if abs(canvasView.minimumZoomScale - minScale) > 0.001 {
            canvasView.minimumZoomScale = minScale
        }
        if abs(canvasView.maximumZoomScale - 5.0) > 0.001 {
            canvasView.maximumZoomScale = 5.0
        }

        // Prefer fitting width cleanly when portrait/readable, capped cleanly between minScale and max(fitScale, 1.0)
        let preferredScale = min(max(widthScale, minScale), max(fitScale, 1.0))
        if abs(canvasView.zoomScale - preferredScale) > 0.001 {
            canvasView.setZoomScale(preferredScale, animated: animated)
        }

        let targetContentSize = CGSize(
            width: baseCanvasSize.width * canvasView.zoomScale,
            height: baseCanvasSize.height * canvasView.zoomScale
        )
        if abs(canvasView.contentSize.width - targetContentSize.width) > 0.5
            || abs(canvasView.contentSize.height - targetContentSize.height) > 0.5 {
            canvasView.contentSize = targetContentSize
        }

        syncPDFBackgroundTransform(force: true)
        updateContentInsets()
        imageLayerController.syncLayout()
    }

    private func updateZoomLimitsForViewport() {
        guard bounds.width > 0, bounds.height > 0,
              baseCanvasSize.width > 0, baseCanvasSize.height > 0 else {
            return
        }
        let availableWidth = max(bounds.width - 24, 80)
        let availableHeight = max(bounds.height - 24, 80)
        let fitScale = min(availableWidth / baseCanvasSize.width, availableHeight / baseCanvasSize.height)
        let minScale = min(max(fitScale, 0.35), 1.0)
        if abs(canvasView.minimumZoomScale - minScale) > 0.001 {
            canvasView.minimumZoomScale = minScale
        }
        if abs(canvasView.maximumZoomScale - 5.0) > 0.001 {
            canvasView.maximumZoomScale = 5.0
        }
    }

    private func ensureBackgroundAtBack() {
        if canvasView.subviews.first !== pdfPageView {
            canvasView.sendSubviewToBack(pdfPageView)
        }
        imageLayerController.ensureLayerOrder()
    }

    private func syncPDFBackgroundTransform(force: Bool) {
        let scale = canvasView.zoomScale
        guard force || abs(lastAppliedBackgroundScale - scale) > 0.0005 else { return }
        lastAppliedBackgroundScale = scale

        let targetTransform = CGAffineTransform(scaleX: scale, y: scale)
        if pdfPageView.transform != targetTransform {
            pdfPageView.transform = targetTransform
        }
        if pdfPageView.layer.position != .zero {
            pdfPageView.layer.position = .zero
        }
    }

    private func updateContentInsets() {
        let scaledWidth = baseCanvasSize.width * canvasView.zoomScale
        let scaledHeight = baseCanvasSize.height * canvasView.zoomScale

        let horizontalInset = max((bounds.width - scaledWidth) * 0.5, 12)
        let topInset = max((bounds.height - scaledHeight) * 0.5, 16)
        let bottomInset = max(topInset, 32)

        let current = canvasView.contentInset
        if abs(current.top - topInset) > 0.5
            || abs(current.left - horizontalInset) > 0.5
            || abs(current.bottom - bottomInset) > 0.5
            || abs(current.right - horizontalInset) > 0.5 {
            canvasView.contentInset = UIEdgeInsets(
                top: topInset,
                left: horizontalInset,
                bottom: bottomInset,
                right: horizontalInset
            )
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

    func markDirtyAndPersistNow() {
        hasUnsavedChanges = true
        persistCurrentDrawingNow()
    }

    func persistCurrentDrawingNow() {
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        guard hasUnsavedChanges,
              let documentID = loadedDocumentID,
              let pageIndex = loadedPageIndex else {
            return
        }
        hasUnsavedChanges = false
        isUpdatingFromCanvas = true
        store?.savePDFAnnotation(canvasView.drawing, documentID: documentID, pageIndex: pageIndex)
        isUpdatingFromCanvas = false
    }

    // MARK: - PKCanvasViewDelegate / UIScrollViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        requestFocus()
        imageLayerController.deselect()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoadingPage, !isUpdatingFromCanvas else { return }

        isUpdatingFromCanvas = true
        let result = shapeSnapCoordinator.postProcessLatestStroke(
            on: canvasView,
            laserOverlay: laserOverlayController
        )
        isUpdatingFromCanvas = false

        // Laser Pointer trails are ephemeral and never dirty or persist the page
        if result == .ephemeralLaser {
            return
        }

        hasUnsavedChanges = true
        controller?.refreshUndoState()
        scheduleDebouncedSave()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        imageLayerController.syncLayout()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        syncPDFBackgroundTransform(force: false)
        updateContentInsets()
        imageLayerController.syncLayout()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        syncPDFBackgroundTransform(force: false)
        updateContentInsets()
        imageLayerController.syncLayout()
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
        toolPickerManager.registerInsertImagesHandler(for: paneSlot) { [weak controller] images in
            controller?.insertImages(images)
        }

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
        toolPickerManager.registerInsertImagesHandler(for: paneSlot) { [weak controller] images in
            controller?.insertImages(images)
        }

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
        uiView.cancelPendingWork()
        uiView.toolPickerManager?.unregisterCanvas(uiView.canvasView)
    }
}
