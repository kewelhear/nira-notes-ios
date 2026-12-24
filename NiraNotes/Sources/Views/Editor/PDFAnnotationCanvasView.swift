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

    @ObservationIgnored fileprivate weak var containerView: NiraPDFScrollContainerView?

    func goToPage(_ index: Int) {
        containerView?.scrollToPage(index, animated: true)
    }

    func nextPage() {
        goToPage(min(currentPageIndex + 1, max(pageCount - 1, 0)))
    }

    func previousPage() {
        goToPage(max(currentPageIndex - 1, 0))
    }

    func undo() {
        containerView?.undoActivePage()
    }

    func redo() {
        containerView?.redoActivePage()
    }

    func clearCurrentPage() {
        containerView?.clearActivePage()
    }

    func resetZoom() {
        containerView?.fitWidthToViewport(animated: true)
    }

    func requestFocus() {
        containerView?.requestFocusOnActivePage()
    }

    func saveAll() {
        containerView?.persistAllMountedDrawingsNow()
    }

    func insertImages(_ images: [UIImage]) {
        containerView?.insertImagesOnActivePage(images)
    }

    func captureViewportSnapshot() -> UIImage? {
        guard let containerView else { return nil }
        return PageSnapshotRenderer.captureView(containerView)
    }

    func reloadAfterMutation(
        documentID: UUID,
        pdfURL: URL,
        revision: Int,
        scrollToPageIndex: Int? = nil
    ) {
        containerView?.reloadDocumentPreservingViewport(
            documentID: documentID,
            pdfURL: pdfURL,
            revision: revision,
            scrollToPageIndex: scrollToPageIndex
        )
    }

    func setInPlaceTranslation(
        pageIndex: Int,
        blocks: [TranslatedTextBlock],
        visible: Bool
    ) {
        containerView?.setInPlaceTranslation(
            pageIndex: pageIndex,
            blocks: blocks,
            visible: visible
        )
    }

    func setInPlaceTranslationVisible(_ visible: Bool) {
        containerView?.setInPlaceTranslationVisible(visible)
    }

    func clearInPlaceTranslation() {
        containerView?.clearInPlaceTranslation()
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
        let activeSlot = containerView?.activeSlotView
        let undoManager = activeSlot?.canvasView.undoManager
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

/// High-resolution vector PDF page rendered asynchronously via `CATiledLayer`.
/// Keeps PDF text, charts, and equations razor-sharp from 0.75x to 4.0x zoom without blocking the Main Thread.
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

        layer.borderColor = UIColor.separator.withAlphaComponent(0.35).cgColor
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

/// Interactive single PDF page mounted inside `NiraPDFScrollContainerView`'s `pagesContentView`.
/// Inner `PKCanvasView` scrolling and gestures are disabled so the single outer `UIScrollView`
/// smoothly handles continuous vertical scrolling & 2-finger pinch-zoom across all PDF pages.
final class PDFPageSlotView: UIView, PKCanvasViewDelegate {
    let pdfPageView = TiledPDFPageUIView()
    let translationOverlayView = PageTranslationOverlayUIView()
    let canvasView = PKCanvasView()
    let imageLayerController = PageImageLayerController()
    let shapeSnapCoordinator = DrawHoldShapeCoordinator()
    let laserOverlayController = LaserPointerOverlayController()

    weak var toolPickerManager: WorkspaceToolPickerManager? {
        didSet {
            shapeSnapCoordinator.updateToolPickerManager(toolPickerManager)
        }
    }
    weak var store: LibraryStore?
    var documentID: UUID?
    var paneSlot: EditorPaneSlot = .primary
    private(set) var pageIndex: Int = -1
    private(set) var pageID: UUID?
    private(set) var pageCanvasSize: CGSize = PageOrientation.portrait.pageSize

    var onDrawingChanged: ((UUID, PKDrawing) -> Void)?
    var onUndoStateChanged: (() -> Void)?
    var onPageBecameActive: ((Int) -> Void)?
    var onStrokeDidBegin: (() -> Void)?
    var onStrokeDidEnd: (() -> Void)?

    private(set) var isActivelyDrawing: Bool = false
    private var isLoadingDrawing = false
    private var isUpdatingFromCanvas = false
    private var hasUnsavedChanges = false
    private var pendingSaveWorkItem: DispatchWorkItem?
    private var loadPageTask: Task<Void, Never>?
    private var pageLoadGeneration: Int = 0

    override init(frame: CGRect) {
        super.init(frame: frame.integral)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    private func setupViews() {
        backgroundColor = .white
        clipsToBounds = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 3)

        addSubview(pdfPageView)

        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        // Always force .light so black and dark inks render in true colors regardless of iPadOS Dark Mode
        canvasView.overrideUserInterfaceStyle = .light
        // Outer single UIScrollView owns all scrolling and pinch-zoom exclusively
        canvasView.isScrollEnabled = false
        canvasView.bounces = false
        canvasView.bouncesZoom = false
        canvasView.showsVerticalScrollIndicator = false
        canvasView.showsHorizontalScrollIndicator = false
        canvasView.minimumZoomScale = 1.0
        canvasView.maximumZoomScale = 1.0
        canvasView.zoomScale = 1.0
        canvasView.pinchGestureRecognizer?.isEnabled = false
        canvasView.panGestureRecognizer.isEnabled = false
        canvasView.delegate = self

        let focusRecognizer = PassiveFocusGestureRecognizer { [weak self] in
            guard let self, !self.isActivelyDrawing else { return }
            if self.toolPickerManager?.activePane != self.paneSlot {
                self.requestFocus()
            }
        }
        canvasView.addGestureRecognizer(focusRecognizer)

        addSubview(canvasView)

        // Z-order inside slot (bottom -> top):
        // pdfPageView -> imageLayerController.canvasLayerView -> translationOverlayView -> canvasView -> selectionHUDView
        imageLayerController.attach(to: self, canvasView: canvasView, above: pdfPageView)
        insertSubview(translationOverlayView, belowSubview: canvasView)

        shapeSnapCoordinator.attach(to: canvasView, toolPickerManager: toolPickerManager)
        laserOverlayController.attach(to: canvasView)

        disableInternalScrollAndZoomGestures()
        syncChildFrames()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        disableInternalScrollAndZoomGestures()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(rect: bounds).cgPath
        syncChildFrames()
    }

    private func disableInternalScrollAndZoomGestures() {
        canvasView.isScrollEnabled = false
        canvasView.panGestureRecognizer.isEnabled = false
        canvasView.pinchGestureRecognizer?.isEnabled = false
        for recognizer in canvasView.gestureRecognizers ?? [] where recognizer !== canvasView.drawingGestureRecognizer {
            if recognizer is UIPinchGestureRecognizer || recognizer is UIPanGestureRecognizer {
                recognizer.isEnabled = false
            }
        }
    }

    /// Cancels an accidental 1-finger ink touch in `.anyInput` mode when the user begins a 2-finger pinch/pan.
    func cancelInFlightFingerStroke() {
        guard canvasView.drawingPolicy == .anyInput else { return }
        let drawingGesture = canvasView.drawingGestureRecognizer
        if drawingGesture.isEnabled {
            drawingGesture.isEnabled = false
            drawingGesture.isEnabled = true
        }
    }

    private func syncChildFrames() {
        let baseSize = bounds.size.width > 1 ? bounds.size : pageCanvasSize
        // Integral pixel-aligned bounds prevent subpixel shimmer/jitter during handwriting
        let rect = CGRect(origin: .zero, size: baseSize).integral
        if pdfPageView.frame != rect {
            pdfPageView.frame = rect
        }
        if imageLayerController.canvasLayerView.frame != rect {
            imageLayerController.canvasLayerView.frame = rect
        }
        if translationOverlayView.frame != rect {
            translationOverlayView.frame = rect
        }

        // Dynamic supersampled PKCanvasView: up to 2.5x, capped at max 4096 pt edge for huge PDF pages
        let m = NiraCanvasScale.multiplier(for: rect.size)
        let hiResSize = CGSize(width: (rect.width * m).rounded(), height: (rect.height * m).rounded())
        let hiResBounds = CGRect(origin: .zero, size: hiResSize)
        let targetTransform = CGAffineTransform(scaleX: 1.0 / m, y: 1.0 / m)
        let targetCenter = CGPoint(x: rect.midX, y: rect.midY)

        if canvasView.transform != targetTransform {
            canvasView.transform = targetTransform
        }
        if canvasView.bounds != hiResBounds {
            canvasView.bounds = hiResBounds
        }
        if canvasView.center != targetCenter {
            canvasView.center = targetCenter
        }
        if abs(canvasView.contentSize.width - hiResSize.width) > 0.5
            || abs(canvasView.contentSize.height - hiResSize.height) > 0.5 {
            canvasView.contentSize = hiResSize
        }

        imageLayerController.ensureLayerOrder()
        if let canvasIdx = subviews.firstIndex(of: canvasView),
           let transIdx = subviews.firstIndex(of: translationOverlayView),
           transIdx > canvasIdx {
            insertSubview(translationOverlayView, belowSubview: canvasView)
        }
        imageLayerController.syncLayout()
    }

    func applyZoomCrispness(scale: CGFloat) {
        guard !isActivelyDrawing else { return }
        // CATiledLayer on pdfPageView and supersampled PKCanvasView stay natively crisp;
        // only update translation overlay labels.
        translationOverlayView.applyZoomScale(scale)
    }

    func setPencilOnly(_ pencilOnly: Bool) {
        let targetPolicy: PKCanvasViewDrawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        if canvasView.drawingPolicy != targetPolicy {
            canvasView.drawingPolicy = targetPolicy
        }
    }

    func requestFocus() {
        toolPickerManager?.focus(canvas: canvasView, in: paneSlot)
    }

    func insertImages(_ images: [UIImage]) {
        imageLayerController.insertImages(images)
    }

    func loadPage(
        pageIndex: Int,
        pageID: UUID,
        pdfPage: PDFPage,
        document: PDFDocument,
        canvasSize: CGSize
    ) {
        if self.pageIndex == pageIndex && self.pageID == pageID { return }

        persistCurrentDrawingNow()
        loadPageTask?.cancel()
        shapeSnapCoordinator.clearPendingSnap()

        self.pageIndex = pageIndex
        self.pageID = pageID
        self.pageCanvasSize = canvasSize
        hasUnsavedChanges = false
        pageLoadGeneration += 1
        let expectedGeneration = pageLoadGeneration
        let targetMultiplier = NiraCanvasScale.multiplier(for: canvasSize)

        isLoadingDrawing = true
        pdfPageView.setPage(pdfPage, document: document, canvasSize: canvasSize)
        canvasView.drawing = PKDrawing()
        canvasView.undoManager?.removeAllActions()
        isLoadingDrawing = false

        syncChildFrames()
        onUndoStateChanged?()

        guard let documentID, let store else { return }

        imageLayerController.loadPage(
            documentID: documentID,
            metadataURL: store.pdfImagesMetadataURL(documentID: documentID, pageID: pageID),
            imagesDirectoryURL: store.imagesDirectoryURL(for: documentID),
            pageCanvasSize: canvasSize,
            store: store
        )

        let annotationURL = store.pdfAnnotationURL(documentID: documentID, pageID: pageID)
        loadPageTask = Task { [weak self] in
            let savedDrawing = await Task.detached(priority: .userInitiated) {
                let raw = LibraryStore.readDrawing(at: annotationURL)
                return LibraryStore.toSupersampledDrawing(
                    raw,
                    pageSize: canvasSize,
                    multiplier: targetMultiplier
                )
            }.value

            guard let self,
                  !Task.isCancelled,
                  self.pageLoadGeneration == expectedGeneration,
                  self.pageID == pageID else {
                return
            }

            guard !self.hasUnsavedChanges else { return }

            self.isLoadingDrawing = true
            self.canvasView.drawing = savedDrawing
            self.canvasView.undoManager?.removeAllActions()
            self.isLoadingDrawing = false
            self.onUndoStateChanged?()
        }
    }

    func cancelPendingWork() {
        loadPageTask?.cancel()
        loadPageTask = nil
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        imageLayerController.cancelPendingWork()
        shapeSnapCoordinator.clearPendingSnap()
    }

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
        guard hasUnsavedChanges, let pageID else { return }
        hasUnsavedChanges = false
        isUpdatingFromCanvas = true
        onDrawingChanged?(pageID, canvasView.drawing)
        isUpdatingFromCanvas = false
    }

    // MARK: - PKCanvasViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        isActivelyDrawing = true
        onStrokeDidBegin?()
        imageLayerController.deselect()
        if toolPickerManager?.activePane != paneSlot {
            requestFocus()
        }
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        isActivelyDrawing = false
        onStrokeDidEnd?()
        requestFocus()
        if pageIndex >= 0 {
            onPageBecameActive?(pageIndex)
        }
        onUndoStateChanged?()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoadingDrawing, !isUpdatingFromCanvas else { return }

        isUpdatingFromCanvas = true
        let result = shapeSnapCoordinator.postProcessLatestStroke(
            on: canvasView,
            laserOverlay: laserOverlayController
        )
        isUpdatingFromCanvas = false

        if result == .ephemeralLaser {
            return
        }

        hasUnsavedChanges = true
        if !isActivelyDrawing {
            onUndoStateChanged?()
        }
        scheduleDebouncedSave()
    }
}

private struct PDFTranslationState {
    let pageIndex: Int
    let blocks: [TranslatedTextBlock]
    var isVisible: Bool
}

/// Single native UIKit `UIScrollView` continuous vertical PDF container (Acrobat / GoodNotes style).
/// Stacks all PDF pages vertically with 16 pt spacing inside one zoomable `pagesContentView`,
/// handles smooth 0.75x–4.0x pinch-zoom and scrolling with zero gesture clashes,
/// hosts the single top-level `UIPencilInteraction`, and virtualizes pages.
final class NiraPDFScrollContainerView: UIView, UIScrollViewDelegate {
    let scrollView = NiraScrollView()
    let pagesContentView = UIView()
    private let addPageButton = UIButton(type: .system)
    private let loadingIndicator = UIActivityIndicatorView(style: .large)

    /// Single top-level Apple Pencil double-tap interaction owned by the container (strong delegate ref).
    private var pencilDoubleTapCoordinator: PencilDoubleTapCoordinator?
    private let pencilInteraction = UIPencilInteraction()

    weak var toolPickerManager: WorkspaceToolPickerManager?
    weak var controller: PDFEditorController?
    weak var store: LibraryStore?
    var paneSlot: EditorPaneSlot = .primary
    var onRequestAddPageAtEnd: (() -> Void)?

    private(set) var loadedDocumentID: UUID?
    private(set) var loadedRevision: Int = -1
    private var pdfDocument: PDFDocument?
    private var pageIDs: [UUID] = []
    private var pageSizes: [CGSize] = []
    private var pageFrames: [CGRect] = []
    private var placeholderViews: [UIView] = []
    private var mountedSlots: [Int: PDFPageSlotView] = [:]
    private var baseContentSize: CGSize = .zero
    private var activePageIndex: Int = 0
    private var pendingInitialPageIndex: Int = 0
    private var pencilOnlyMode: Bool = false
    private var scrollMode: DocumentScrollMode = .oneFinger
    private var hasAppliedInitialFit: Bool = false
    private var lastBoundsSize: CGSize = .zero
    private var loadDocumentTask: Task<Void, Never>?
    private var translationState: PDFTranslationState?

    private let pageSpacing: CGFloat = 16
    private let topPadding: CGFloat = 16
    private let addButtonTopGap: CGFloat = 20
    private let addButtonHeight: CGFloat = 50
    private let bottomPadding: CGFloat = 36

    var isActivelyDrawing: Bool {
        mountedSlots.values.contains { $0.isActivelyDrawing }
    }

    var activeSlotView: PDFPageSlotView? {
        if let slot = mountedSlots[activePageIndex] {
            return slot
        }
        return mountedSlots.sorted(by: { $0.key < $1.key }).first?.value
    }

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

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.backgroundColor = .clear
        scrollView.delegate = self
        scrollView.isScrollEnabled = true
        scrollView.isUserInteractionEnabled = true
        scrollView.minimumZoomScale = 0.75
        scrollView.maximumZoomScale = 4.0
        scrollView.bouncesZoom = true
        scrollView.bounces = true
        scrollView.alwaysBounceVertical = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.decelerationRate = NiraScrollView.weightedDecelerationRate
        scrollView.delaysContentTouches = false
        scrollView.canCancelContentTouches = true
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.showsVerticalScrollIndicator = true
        scrollView.showsHorizontalScrollIndicator = true
        // Re-apply after setting zoom limits so lazily-created pinchGestureRecognizer also excludes Apple Pencil
        scrollView.configureScrollBehavior()

        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        pagesContentView.backgroundColor = .clear
        scrollView.addSubview(pagesContentView)

        var buttonConfig = UIButton.Configuration.tinted()
        buttonConfig.title = "Yeni Sayfa Ekle"
        buttonConfig.image = UIImage(systemName: "plus.circle.fill")
        buttonConfig.imagePadding = 8
        buttonConfig.cornerStyle = .large
        buttonConfig.baseForegroundColor = .systemBlue
        buttonConfig.baseBackgroundColor = UIColor.systemBlue.withAlphaComponent(0.14)
        addPageButton.configuration = buttonConfig
        addPageButton.isHidden = true
        addPageButton.addTarget(self, action: #selector(handleAddPageTapped), for: .touchUpInside)
        pagesContentView.addSubview(addPageButton)

        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        loadingIndicator.hidesWhenStopped = true
        addSubview(loadingIndicator)
        NSLayoutConstraint.activate([
            loadingIndicator.centerXAnchor.constraint(equalTo: centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])

        // Single top-level Apple Pencil double-tap interaction
        let doubleTapCoordinator = PencilDoubleTapCoordinator { [weak self] in
            self?.toolPickerManager?.handlePencilDoubleTap()
        }
        self.pencilDoubleTapCoordinator = doubleTapCoordinator
        pencilInteraction.delegate = doubleTapCoordinator
        addInteraction(pencilInteraction)
    }

    @objc private func handleAddPageTapped() {
        persistAllMountedDrawingsNow()
        onRequestAddPageAtEnd?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 10, bounds.height > 10, !pageFrames.isEmpty else { return }

        let boundsChanged = abs(lastBoundsSize.width - bounds.width) > 0.5
            || abs(lastBoundsSize.height - bounds.height) > 0.5

        if !hasAppliedInitialFit {
            hasAppliedInitialFit = true
            lastBoundsSize = bounds.size
            fitWidthToViewport(animated: false)
            if pendingInitialPageIndex > 0 && pendingInitialPageIndex < pageFrames.count {
                scrollToPage(pendingInitialPageIndex, animated: false)
            }
            updateVisiblePages(force: true)
            activeSlotView?.requestFocus()
        } else if boundsChanged {
            lastBoundsSize = bounds.size
            updateZoomLimitsForViewport()
            updateContentInsets()
            updateVisiblePages(force: false)
        }
    }

    // MARK: - Document Loading & Zoom-Preserving Reload

    func setScrollPolicy(pencilOnly: Bool, scrollMode: DocumentScrollMode) {
        pencilOnlyMode = pencilOnly
        self.scrollMode = scrollMode
        scrollView.updateScrollPolicy(pencilOnly: pencilOnly, scrollMode: scrollMode)
        for slot in mountedSlots.values {
            slot.setPencilOnly(pencilOnly)
        }
    }

    func loadDocument(documentID: UUID, pdfURL: URL, initialPageIndex: Int, revision: Int) {
        guard loadedDocumentID != documentID else { return }

        persistAllMountedDrawingsNow()
        loadDocumentTask?.cancel()
        unmountAllSlots()
        clearPlaceholders()

        loadedDocumentID = documentID
        loadedRevision = revision
        pdfDocument = nil
        pageIDs = []
        pageSizes = []
        pageFrames = []
        baseContentSize = .zero
        translationState = nil
        hasAppliedInitialFit = false
        addPageButton.isHidden = true
        pendingInitialPageIndex = max(initialPageIndex, 0)
        activePageIndex = pendingInitialPageIndex

        loadingIndicator.startAnimating()

        // Parse PDFDocument and compute all canonical page sizes off the Main Thread
        loadDocumentTask = Task { [weak self] in
            let loaded: (PDFDocument, [CGSize])? = await Task.detached(priority: .userInitiated) {
                guard let doc = PDFDocument(url: pdfURL), doc.pageCount > 0 else { return nil }
                var sizes: [CGSize] = []
                sizes.reserveCapacity(doc.pageCount)
                for idx in 0..<doc.pageCount {
                    if let page = doc.page(at: idx) {
                        sizes.append(PDFPageGeometry.canonicalCanvasSize(for: page))
                    } else {
                        sizes.append(PageOrientation.portrait.pageSize)
                    }
                }
                return (doc, sizes)
            }.value

            guard let self, !Task.isCancelled, self.loadedDocumentID == documentID else { return }

            self.loadingIndicator.stopAnimating()
            guard let (doc, sizes) = loaded else { return }

            self.pdfDocument = doc
            self.pageSizes = sizes
            self.pageIDs = self.store?.ensurePDFPageIDs(for: documentID, actualPageCount: sizes.count)
                ?? (0..<sizes.count).map { _ in UUID() }

            let clampedInitial = min(max(initialPageIndex, 0), max(sizes.count - 1, 0))
            self.pendingInitialPageIndex = clampedInitial
            self.activePageIndex = clampedInitial
            self.controller?.syncPageStateAsync(pageIndex: clampedInitial, pageCount: sizes.count)

            self.buildVerticalPageStack(preservingZoom: nil)

            if self.bounds.width > 10 && self.bounds.height > 10 {
                self.hasAppliedInitialFit = true
                self.lastBoundsSize = self.bounds.size
                self.fitWidthToViewport(animated: false)
                if clampedInitial > 0 {
                    self.scrollToPage(clampedInitial, animated: false)
                }
                self.updateVisiblePages(force: true)
                self.activeSlotView?.requestFocus()
            }
        }
    }

    /// Reloads the PDF after page insert / duplicate / rotate / delete / reorder WITHOUT resetting `zoomScale`.
    func reloadDocumentPreservingViewport(
        documentID: UUID,
        pdfURL: URL,
        revision: Int,
        scrollToPageIndex: Int? = nil
    ) {
        guard loadedDocumentID == documentID else {
            loadDocument(documentID: documentID, pdfURL: pdfURL, initialPageIndex: scrollToPageIndex ?? 0, revision: revision)
            return
        }

        persistAllMountedDrawingsNow()
        loadDocumentTask?.cancel()
        loadedRevision = revision

        let hadInitialFit = hasAppliedInitialFit
        let savedZoom = max(scrollView.zoomScale, 0.01)
        let savedOffset = scrollView.contentOffset

        loadDocumentTask = Task { [weak self] in
            let loaded: (PDFDocument, [CGSize])? = await Task.detached(priority: .userInitiated) {
                guard let doc = PDFDocument(url: pdfURL), doc.pageCount > 0 else { return nil }
                var sizes: [CGSize] = []
                sizes.reserveCapacity(doc.pageCount)
                for idx in 0..<doc.pageCount {
                    if let page = doc.page(at: idx) {
                        sizes.append(PDFPageGeometry.canonicalCanvasSize(for: page))
                    } else {
                        sizes.append(PageOrientation.portrait.pageSize)
                    }
                }
                return (doc, sizes)
            }.value

            guard let self, !Task.isCancelled, self.loadedDocumentID == documentID else { return }
            guard let (doc, sizes) = loaded else { return }

            // Unmount old slots so TiledPDFPageUIView & PKCanvasView rebind cleanly to fresh PDFPages & UUIDs
            self.unmountAllSlots()

            self.pdfDocument = doc
            self.pageSizes = sizes
            self.pageIDs = self.store?.ensurePDFPageIDs(for: documentID, actualPageCount: sizes.count)
                ?? (0..<sizes.count).map { _ in UUID() }

            let clampedActive = min(max(scrollToPageIndex ?? self.activePageIndex, 0), max(sizes.count - 1, 0))
            self.activePageIndex = clampedActive
            self.translationState = nil

            self.buildVerticalPageStack(preservingZoom: hadInitialFit ? savedZoom : nil)
            self.updateZoomLimitsForViewport()
            self.updateContentInsets()

            if let targetIndex = scrollToPageIndex {
                self.scrollToPage(targetIndex, animated: true)
            } else if hadInitialFit {
                let minY = -self.scrollView.contentInset.top
                let maxY = max(minY, self.scrollView.contentSize.height + self.scrollView.contentInset.bottom - self.bounds.height)
                let minX = -self.scrollView.contentInset.left
                let maxX = max(minX, self.scrollView.contentSize.width + self.scrollView.contentInset.right - self.bounds.width)
                let clampedOffset = CGPoint(
                    x: min(max(savedOffset.x, minX), maxX),
                    y: min(max(savedOffset.y, minY), maxY)
                )
                self.scrollView.setContentOffset(clampedOffset, animated: false)
            } else if self.bounds.width > 10 && self.bounds.height > 10 {
                self.hasAppliedInitialFit = true
                self.lastBoundsSize = self.bounds.size
                self.fitWidthToViewport(animated: false)
            }

            self.updateVisiblePages(force: true)
            self.applyCrispnessToMountedSlots(scale: self.scrollView.zoomScale)
            self.controller?.syncPageStateAsync(pageIndex: self.activePageIndex, pageCount: sizes.count)
            self.controller?.refreshUndoState()
        }
    }

    private func buildVerticalPageStack(preservingZoom: CGFloat?) {
        clearPlaceholders()
        guard !pageSizes.isEmpty else {
            addPageButton.isHidden = true
            return
        }

        let maxWidth = ceil(max(pageSizes.map(\.width).max() ?? PageOrientation.portrait.pageSize.width, 320))
        var frames: [CGRect] = []
        frames.reserveCapacity(pageSizes.count)

        var y = topPadding
        for (i, size) in pageSizes.enumerated() {
            let x = ((maxWidth - size.width) * 0.5).rounded()
            let frame = CGRect(x: x, y: y.rounded(), width: size.width, height: size.height).integral
            frames.append(frame)

            let placeholder = UIView(frame: frame)
            placeholder.backgroundColor = .white
            placeholder.layer.borderColor = UIColor.separator.withAlphaComponent(0.30).cgColor
            placeholder.layer.borderWidth = 0.5
            placeholder.isUserInteractionEnabled = false
            pagesContentView.insertSubview(placeholder, at: 0)
            placeholderViews.append(placeholder)

            y = frame.maxY
            if i < pageSizes.count - 1 {
                y += pageSpacing
            }
        }

        pageFrames = frames

        let buttonWidth = min(maxWidth * 0.55, 340).rounded()
        addPageButton.isHidden = false
        addPageButton.frame = CGRect(
            x: ((maxWidth - buttonWidth) * 0.5).rounded(),
            y: (y + addButtonTopGap).rounded(),
            width: buttonWidth,
            height: addButtonHeight
        ).integral
        pagesContentView.bringSubviewToFront(addPageButton)

        baseContentSize = CGSize(width: maxWidth, height: ceil(y + addButtonTopGap + addButtonHeight + bottomPadding))

        if let preservedZoom = preservingZoom, preservedZoom > 0.01 {
            pagesContentView.bounds = CGRect(origin: .zero, size: baseContentSize).integral
            pagesContentView.center = CGPoint(
                x: (baseContentSize.width * preservedZoom * 0.5).rounded(),
                y: (baseContentSize.height * preservedZoom * 0.5).rounded()
            )
            scrollView.contentSize = CGSize(
                width: (baseContentSize.width * preservedZoom).rounded(),
                height: (baseContentSize.height * preservedZoom).rounded()
            )
        } else {
            pagesContentView.transform = .identity
            pagesContentView.bounds = CGRect(origin: .zero, size: baseContentSize).integral
            pagesContentView.center = CGPoint(
                x: (baseContentSize.width * 0.5).rounded(),
                y: (baseContentSize.height * 0.5).rounded()
            )
            scrollView.zoomScale = 1.0
            scrollView.contentSize = baseContentSize
        }
    }

    private func clearPlaceholders() {
        for v in placeholderViews {
            v.removeFromSuperview()
        }
        placeholderViews.removeAll()
    }

    // MARK: - Zoom & Centering

    private func computeMinZoomScale() -> CGFloat {
        guard bounds.width > 10, baseContentSize.width > 0 else { return 0.75 }
        let fitWidth = max((bounds.width - 32) / baseContentSize.width, 0.35)
        return min(0.75, fitWidth)
    }

    private func updateZoomLimitsForViewport() {
        let minScale = computeMinZoomScale()
        if abs(scrollView.minimumZoomScale - minScale) > 0.001 {
            scrollView.minimumZoomScale = minScale
        }
        if abs(scrollView.maximumZoomScale - 4.0) > 0.001 {
            scrollView.maximumZoomScale = 4.0
        }
    }

    func fitWidthToViewport(animated: Bool) {
        guard bounds.width > 10, baseContentSize.width > 0 else { return }
        updateZoomLimitsForViewport()
        let widthScale = max((bounds.width - 32) / baseContentSize.width, scrollView.minimumZoomScale)
        let targetScale = min(max(widthScale, scrollView.minimumZoomScale), 1.05)
        scrollView.setZoomScale(targetScale, animated: animated)
        updateContentInsets()
        if !animated {
            applyCrispnessToMountedSlots(scale: targetScale)
        }
    }

    private func updateContentInsets() {
        let scaledWidth = baseContentSize.width * scrollView.zoomScale
        let scaledHeight = baseContentSize.height * scrollView.zoomScale

        let horizontalInset = max(((bounds.width - scaledWidth) * 0.5).rounded(), 12)
        let topInset = max(((bounds.height - scaledHeight) * 0.5).rounded(), 0)
        let bottomInset: CGFloat = 16

        let current = scrollView.contentInset
        if abs(current.top - topInset) > 0.5
            || abs(current.left - horizontalInset) > 0.5
            || abs(current.bottom - bottomInset) > 0.5
            || abs(current.right - horizontalInset) > 0.5 {
            scrollView.contentInset = UIEdgeInsets(
                top: topInset,
                left: horizontalInset,
                bottom: bottomInset,
                right: horizontalInset
            )
        }
    }

    // MARK: - Windowed Virtualization (±1 around visible PDF pages)

    private func updateVisiblePages(force: Bool) {
        guard !pageFrames.isEmpty,
              let pdfDocument,
              let documentID = loadedDocumentID else {
            return
        }

        let zoom = max(scrollView.zoomScale, 0.01)
        let visibleTop = scrollView.contentOffset.y / zoom
        let visibleBottom = (scrollView.contentOffset.y + bounds.height) / zoom
        let visibleCenterY = (visibleTop + visibleBottom) * 0.5

        var firstVisible = pageFrames.count - 1
        var lastVisible = 0
        var bestIndex = activePageIndex
        var bestDistance = CGFloat.greatestFiniteMagnitude

        for (index, frame) in pageFrames.enumerated() {
            let dist = abs(frame.midY - visibleCenterY)
            if dist < bestDistance {
                bestDistance = dist
                bestIndex = index
            }
            if frame.maxY >= visibleTop - 160 && frame.minY <= visibleBottom + 160 {
                firstVisible = min(firstVisible, index)
                lastVisible = max(lastVisible, index)
            }
        }

        if firstVisible > lastVisible {
            firstVisible = bestIndex
            lastVisible = bestIndex
        }

        let mountStart = max(0, firstVisible - 1)
        let mountEnd = min(pageFrames.count - 1, lastVisible + 1)
        let desiredIndices = Set(mountStart...mountEnd)

        // Unmount distant PDF pages outside ±1 window to keep memory footprint ultra-low
        for (idx, slot) in mountedSlots where !desiredIndices.contains(idx) {
            slot.persistCurrentDrawingNow()
            slot.cancelPendingWork()
            toolPickerManager?.unregisterCanvas(slot.canvasView)
            slot.removeFromSuperview()
            mountedSlots.removeValue(forKey: idx)
        }

        // Mount visible ±1 PDF pages
        for idx in mountStart...mountEnd where idx < pdfDocument.pageCount && idx < pageIDs.count {
            guard let pdfPage = pdfDocument.page(at: idx) else { continue }
            let resolvedPageID = pageIDs[idx]
            if let existing = mountedSlots[idx] {
                if force {
                    existing.frame = pageFrames[idx]
                    applyTranslationOverlay(to: existing)
                }
            } else {
                let pageScale = NiraCanvasScale.multiplier(for: pageSizes[idx])
                let slot = PDFPageSlotView(frame: pageFrames[idx])
                slot.documentID = documentID
                slot.store = store
                slot.paneSlot = paneSlot
                slot.toolPickerManager = toolPickerManager
                slot.setPencilOnly(pencilOnlyMode)

                slot.onDrawingChanged = { [weak self] changedPageID, drawing in
                    self?.store?.savePDFAnnotation(
                        drawing,
                        documentID: documentID,
                        pageID: changedPageID,
                        canvasScale: pageScale
                    )
                }
                slot.onUndoStateChanged = { [weak self] in
                    self?.controller?.refreshUndoState()
                }
                slot.onPageBecameActive = { [weak self] activeIdx in
                    self?.setActivePageIndex(activeIdx)
                }
                slot.onStrokeDidBegin = { [weak self] in
                    self?.scrollView.isPencilDrawing = true
                }
                slot.onStrokeDidEnd = { [weak self] in
                    self?.scrollView.isPencilDrawing = false
                }

                pagesContentView.addSubview(slot)
                pagesContentView.bringSubviewToFront(addPageButton)
                mountedSlots[idx] = slot

                toolPickerManager?.registerCanvas(slot.canvasView, widthScale: pageScale)
                slot.loadPage(
                    pageIndex: idx,
                    pageID: resolvedPageID,
                    pdfPage: pdfPage,
                    document: pdfDocument,
                    canvasSize: pageSizes[idx]
                )
                slot.applyZoomCrispness(scale: scrollView.zoomScale)
                applyTranslationOverlay(to: slot)
            }
        }

        setActivePageIndex(bestIndex)
    }

    private func setActivePageIndex(_ index: Int) {
        let count = max(pageSizes.count, 1)
        let clamped = min(max(index, 0), count - 1)
        guard activePageIndex != clamped else { return }
        activePageIndex = clamped
        controller?.syncPageStateAsync(pageIndex: clamped, pageCount: count)
        controller?.refreshUndoState()
    }

    private func applyCrispnessToMountedSlots(scale: CGFloat) {
        for slot in mountedSlots.values {
            slot.applyZoomCrispness(scale: scale)
        }
    }

    // MARK: - Navigation & Actions

    func scrollToPage(_ index: Int, animated: Bool) {
        guard !pageFrames.isEmpty else { return }
        let clamped = min(max(index, 0), pageFrames.count - 1)
        let targetFrame = pageFrames[clamped]
        let zoom = max(scrollView.zoomScale, 0.01)

        let rawY = targetFrame.minY * zoom - 12
        let minY = -scrollView.contentInset.top
        let maxY = max(minY, scrollView.contentSize.height + scrollView.contentInset.bottom - bounds.height)
        let clampedY = min(max(rawY, minY), maxY)

        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: clampedY), animated: animated)
        setActivePageIndex(clamped)
        updateVisiblePages(force: false)
    }

    func undoActivePage() {
        guard let slot = activeSlotView else { return }
        slot.requestFocus()
        slot.canvasView.undoManager?.undo()
        slot.markDirtyAndPersistNow()
        controller?.refreshUndoState()
    }

    func redoActivePage() {
        guard let slot = activeSlotView else { return }
        slot.requestFocus()
        slot.canvasView.undoManager?.redo()
        slot.markDirtyAndPersistNow()
        controller?.refreshUndoState()
    }

    func clearActivePage() {
        guard let slot = activeSlotView else { return }
        guard !slot.canvasView.drawing.strokes.isEmpty else { return }
        slot.canvasView.drawing = PKDrawing()
        slot.markDirtyAndPersistNow()
        controller?.refreshUndoState()
    }

    func requestFocusOnActivePage() {
        activeSlotView?.requestFocus()
    }

    func insertImagesOnActivePage(_ images: [UIImage]) {
        activeSlotView?.insertImages(images)
    }

    func persistAllMountedDrawingsNow() {
        for slot in mountedSlots.values {
            slot.persistCurrentDrawingNow()
        }
    }

    func cancelAndTeardown() {
        scrollView.isPencilDrawing = false
        pencilInteraction.isEnabled = false
        persistAllMountedDrawingsNow()
        loadDocumentTask?.cancel()
        loadDocumentTask = nil
        unmountAllSlots()
    }

    private func unmountAllSlots() {
        for slot in mountedSlots.values {
            slot.cancelPendingWork()
            toolPickerManager?.unregisterCanvas(slot.canvasView)
            slot.removeFromSuperview()
        }
        mountedSlots.removeAll()
    }

    // MARK: - In-Place Translation Overlay

    func setInPlaceTranslation(
        pageIndex: Int,
        blocks: [TranslatedTextBlock],
        visible: Bool
    ) {
        translationState = PDFTranslationState(
            pageIndex: pageIndex,
            blocks: blocks,
            isVisible: visible
        )
        for slot in mountedSlots.values {
            applyTranslationOverlay(to: slot)
        }
    }

    func setInPlaceTranslationVisible(_ visible: Bool) {
        translationState?.isVisible = visible
        for slot in mountedSlots.values {
            applyTranslationOverlay(to: slot)
        }
    }

    func clearInPlaceTranslation() {
        translationState = nil
        for slot in mountedSlots.values {
            slot.translationOverlayView.clear()
        }
    }

    private func applyTranslationOverlay(to slot: PDFPageSlotView) {
        if let state = translationState, slot.pageIndex == state.pageIndex {
            slot.translationOverlayView.configure(
                blocks: state.blocks,
                backgroundColor: .white,
                textColor: .black,
                isVisible: state.isVisible
            )
            slot.translationOverlayView.applyZoomScale(scrollView.zoomScale)
        } else {
            slot.translationOverlayView.clear()
        }
    }

    // MARK: - UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        pagesContentView
    }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        if !pencilOnlyMode {
            for slot in mountedSlots.values {
                slot.cancelInFlightFingerStroke()
            }
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        if !pencilOnlyMode {
            for slot in mountedSlots.values {
                slot.cancelInFlightFingerStroke()
            }
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateVisiblePages(force: false)
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updateContentInsets()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        updateContentInsets()
        applyCrispnessToMountedSlots(scale: scale)
        updateVisiblePages(force: false)
    }
}

/// Native single-`UIScrollView` continuous vertical multi-page PDF annotation canvas.
struct PDFAnnotationCanvasView: UIViewRepresentable {
    let documentID: UUID
    let pdfURL: URL
    let pdfRevision: Int
    let initialPageIndex: Int
    let pencilOnlyMode: Bool
    let scrollMode: DocumentScrollMode
    let paneSlot: EditorPaneSlot
    let toolPickerManager: WorkspaceToolPickerManager
    let store: LibraryStore
    let controller: PDFEditorController
    let onRequestAddPageAtEnd: () -> Void

    func makeUIView(context: Context) -> NiraPDFScrollContainerView {
        let container = NiraPDFScrollContainerView()
        container.paneSlot = paneSlot
        container.toolPickerManager = toolPickerManager
        container.controller = controller
        container.store = store
        container.onRequestAddPageAtEnd = onRequestAddPageAtEnd
        container.setScrollPolicy(pencilOnly: pencilOnlyMode, scrollMode: scrollMode)

        controller.containerView = container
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
            initialPageIndex: initialPageIndex,
            revision: pdfRevision
        )
        return container
    }

    func updateUIView(_ uiView: NiraPDFScrollContainerView, context: Context) {
        // Never interrupt or re-layout an active stroke while Apple Pencil is touching the screen
        guard !uiView.isActivelyDrawing else { return }

        controller.containerView = uiView
        uiView.paneSlot = paneSlot
        uiView.toolPickerManager = toolPickerManager
        uiView.controller = controller
        uiView.store = store
        uiView.onRequestAddPageAtEnd = onRequestAddPageAtEnd
        uiView.setScrollPolicy(pencilOnly: pencilOnlyMode, scrollMode: scrollMode)

        toolPickerManager.registerUndoRedoHandlers(
            for: paneSlot,
            undo: { [weak controller] in controller?.undo() },
            redo: { [weak controller] in controller?.redo() }
        )
        toolPickerManager.registerInsertImagesHandler(for: paneSlot) { [weak controller] images in
            controller?.insertImages(images)
        }

        // Never touches zoomScale or contentOffset on SwiftUI state updates unless document or PDF structure changed
        if uiView.loadedDocumentID != documentID {
            uiView.loadDocument(
                documentID: documentID,
                pdfURL: pdfURL,
                initialPageIndex: initialPageIndex,
                revision: pdfRevision
            )
        } else if uiView.loadedRevision != pdfRevision {
            uiView.reloadDocumentPreservingViewport(
                documentID: documentID,
                pdfURL: pdfURL,
                revision: pdfRevision
            )
        }
    }

    static func dismantleUIView(_ uiView: NiraPDFScrollContainerView, coordinator: ()) {
        uiView.cancelAndTeardown()
    }
}
