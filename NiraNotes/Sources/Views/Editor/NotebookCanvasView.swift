import Observation
import PencilKit
import SwiftUI
import UIKit

/// Custom `UIScrollView` shared by Notebook and PDF editors that isolates Apple Pencil
/// strokes from scroll/pan/pinch contention, applies heavier controlled deceleration (`0.988`),
/// rejects broad palm touches (`majorRadius > 28`), and locks 1-finger scrolling while Apple Pencil
/// hovers or for `0.35 s` after lifting the tip.
final class NiraDocumentScrollView: UIScrollView, UIGestureRecognizerDelegate {
    private var isPencilOnlyMode: Bool = false
    private var scrollMode: DocumentScrollMode = .oneFinger
    private var isPencilHovering: Bool = false
    private var isPencilStrokeActive: Bool = false
    private var postStrokeLockUntil: CFTimeInterval = 0
    private var postStrokeUnlockWorkItem: DispatchWorkItem?

    private static let palmMajorRadiusThreshold: CGFloat = 28.0
    private static let postStrokeLockDuration: CFTimeInterval = 0.35
    static let weightedDecelerationRate = UIScrollView.DecelerationRate(rawValue: 0.988)

    private var isSingleFingerScrollLocked: Bool {
        isPencilHovering || isPencilStrokeActive || CACurrentMediaTime() < postStrokeLockUntil
    }

    private var requiredPanTouches: Int {
        if scrollMode == .twoFingers || !isPencilOnlyMode || isSingleFingerScrollLocked {
            return 2
        }
        return 1
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureTouchIsolation()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureTouchIsolation()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        configureTouchIsolation()
    }

    func configureTouchIsolation() {
        delaysContentTouches = false
        canCancelContentTouches = true
        decelerationRate = Self.weightedDecelerationRate
        bounces = true
        alwaysBounceVertical = false
        alwaysBounceHorizontal = false
        panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        pinchGestureRecognizer?.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        refreshPanTouchRequirement()
    }

    func updateScrollPolicy(pencilOnly: Bool, scrollMode: DocumentScrollMode) {
        self.isPencilOnlyMode = pencilOnly
        self.scrollMode = scrollMode
        refreshPanTouchRequirement()
    }

    func setPencilHovering(_ hovering: Bool) {
        if hovering {
            postStrokeUnlockWorkItem?.cancel()
            postStrokeUnlockWorkItem = nil
            isPencilHovering = true
            refreshPanTouchRequirement()

            // Immediately abort any accidental 1-finger / palm drift when Apple Pencil approaches the screen
            if panGestureRecognizer.numberOfTouches == 1,
               (panGestureRecognizer.state == .began || panGestureRecognizer.state == .changed) {
                panGestureRecognizer.isEnabled = false
                panGestureRecognizer.isEnabled = true
            }
        } else {
            let wasHovering = isPencilHovering
            isPencilHovering = false
            if wasHovering {
                armPostStrokeScrollLock()
            }
            refreshPanTouchRequirement()
        }
    }

    func setPencilStrokeActive(_ active: Bool) {
        if active {
            postStrokeUnlockWorkItem?.cancel()
            postStrokeUnlockWorkItem = nil
            isPencilStrokeActive = true
            refreshPanTouchRequirement()
        } else {
            isPencilStrokeActive = false
            armPostStrokeScrollLock()
            refreshPanTouchRequirement()
        }
    }

    func cancelPendingLockTimers() {
        postStrokeUnlockWorkItem?.cancel()
        postStrokeUnlockWorkItem = nil
        isPencilHovering = false
        isPencilStrokeActive = false
        postStrokeLockUntil = 0
    }

    private func armPostStrokeScrollLock() {
        postStrokeUnlockWorkItem?.cancel()
        postStrokeLockUntil = CACurrentMediaTime() + Self.postStrokeLockDuration
        let item = DispatchWorkItem { [weak self] in
            self?.refreshPanTouchRequirement()
        }
        postStrokeUnlockWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.postStrokeLockDuration + 0.01, execute: item)
    }

    private func refreshPanTouchRequirement() {
        let target = requiredPanTouches
        if panGestureRecognizer.minimumNumberOfTouches != target {
            panGestureRecognizer.minimumNumberOfTouches = target
        }
    }

    override func touchesShouldCancel(in view: UIView) -> Bool {
        // Allow finger pan & 2-finger pinch-to-zoom to cancel content touches inside pages;
        // Apple Pencil and broad palm touches never reach pan/pinch due to allowedTouchTypes and shouldReceive.
        return true
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer {
            let touchCount = panGestureRecognizer.numberOfTouches
            if touchCount > 0 && touchCount < requiredPanTouches {
                return false
            }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === panGestureRecognizer || gestureRecognizer === pinchGestureRecognizer {
            // 1. Apple Pencil touches must never be intercepted by scroll/zoom
            if touch.type == .pencil {
                return false
            }
            // 2. Reject broad palm / heel-of-hand touches (> 28 pt radius)
            if touch.majorRadius > Self.palmMajorRadiusThreshold {
                return false
            }
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if gestureRecognizer === pinchGestureRecognizer || gestureRecognizer === panGestureRecognizer {
            // Never collide with an Apple Pencil-only drawing gesture recognizer
            if let canvas = otherGestureRecognizer.view as? PKCanvasView,
               otherGestureRecognizer === canvas.drawingGestureRecognizer,
               canvas.drawingPolicy == .pencilOnly {
                return false
            }
            return true
        }
        return false
    }
}

/// Shared internal supersampling scale for `PKCanvasView` across both Notebook and PDF editors.
/// Runs up to `2.5x` for standard pages (A4, A5, B5, US Letter, 16:9) and dynamically caps
/// larger pages (A3, large PDFs) so no canvas dimension exceeds `4096 pt` to keep memory lean.
enum NiraCanvasScale {
    static let multiplier: CGFloat = 2.5
    static let maxEdgeLength: CGFloat = 4096.0

    nonisolated static func multiplier(for pageSize: CGSize) -> CGFloat {
        let maxEdge = max(pageSize.width, pageSize.height, 1.0)
        let safeCap = maxEdgeLength / maxEdge
        return min(max(safeCap, 1.0), multiplier)
    }
}

struct NotebookPageRenderConfig: Equatable, Sendable {
    let id: UUID
    let style: PaperTemplateStyle
}

@MainActor
@Observable
final class NotebookCanvasController {
    var currentPageIndex: Int = 0
    var canUndo: Bool = false
    var canRedo: Bool = false

    @ObservationIgnored fileprivate weak var containerView: NiraNotebookScrollContainerView?

    func scrollToPage(_ index: Int, animated: Bool = true) {
        containerView?.scrollToPage(index, animated: animated)
    }

    func scrollToPage(id: UUID, animated: Bool = true) {
        containerView?.scrollToPage(id: id, animated: animated)
    }

    func nextPage() {
        scrollToPage(currentPageIndex + 1, animated: true)
    }

    func previousPage() {
        scrollToPage(max(currentPageIndex - 1, 0), animated: true)
    }

    func resetZoom() {
        containerView?.fitWidthToViewport(animated: true)
    }

    func undo() {
        containerView?.undoActivePage()
    }

    func redo() {
        containerView?.redoActivePage()
    }

    func clearPage() {
        containerView?.clearActivePage()
    }

    func requestFocus() {
        containerView?.requestFocusOnActivePage()
    }

    func saveNow() {
        containerView?.persistAllMountedDrawingsNow()
    }

    func insertImages(_ images: [UIImage]) {
        containerView?.insertImagesOnActivePage(images)
    }

    func captureViewportSnapshot() -> UIImage? {
        guard let containerView else { return nil }
        return PageSnapshotRenderer.captureView(containerView)
    }

    func setInPlaceTranslation(
        pageID: UUID,
        blocks: [TranslatedTextBlock],
        backgroundColor: UIColor,
        textColor: UIColor,
        visible: Bool
    ) {
        containerView?.setInPlaceTranslation(
            pageID: pageID,
            blocks: blocks,
            backgroundColor: backgroundColor,
            textColor: textColor,
            visible: visible
        )
    }

    func setInPlaceTranslationVisible(_ visible: Bool) {
        containerView?.setInPlaceTranslationVisible(visible)
    }

    func clearInPlaceTranslation() {
        containerView?.clearInPlaceTranslation()
    }

    func syncCurrentPageIndexAsync(_ index: Int) {
        let clamped = max(index, 0)
        guard currentPageIndex != clamped else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.currentPageIndex != clamped {
                self.currentPageIndex = clamped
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

/// Interactive single notebook page mounted inside `NiraNotebookScrollContainerView`'s `pagesContentView`.
/// All scrolling and 2-finger pinch-zoom are disabled on the inner `PKCanvasView` so the single outer
/// native `UIScrollView` handles scrolling & zoom with zero gesture conflicts and zero jump-backs.
final class NotebookPageSlotView: UIView, PKCanvasViewDelegate {
    let paperView = PaperTemplateUIView()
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
    private(set) var pageIndex: Int = 0
    private(set) var pageID: UUID?

    var paperStyle: PaperTemplateStyle = PaperTemplateStyle() {
        didSet {
            guard oldValue != paperStyle else { return }
            let oldSize = oldValue.pageSize
            let newSize = paperStyle.pageSize
            let oldMult = NiraCanvasScale.multiplier(for: oldSize)
            let newMult = NiraCanvasScale.multiplier(for: newSize)

            paperView.apply(style: paperStyle)

            if abs(oldSize.width - newSize.width) > 0.5 || abs(oldSize.height - newSize.height) > 0.5 {
                // If supersampling multiplier changed (e.g. A4 2.5x <-> A3 2.43x), preserve ink alignment
                if abs(oldMult - newMult) > 0.005, !canvasView.drawing.strokes.isEmpty {
                    let ratio = newMult / max(oldMult, 0.01)
                    isUpdatingFromCanvas = true
                    canvasView.drawing = canvasView.drawing.transformed(
                        using: CGAffineTransform(scaleX: ratio, y: ratio)
                    )
                    isUpdatingFromCanvas = false
                }
                imageLayerController.updatePageCanvasSize(newSize)
                toolPickerManager?.updateWidthScale(newMult, for: canvasView)
                syncChildFrames()
            }
        }
    }

    var pageSize: CGSize {
        paperStyle.pageSize
    }

    var canvasScaleMultiplier: CGFloat {
        NiraCanvasScale.multiplier(for: pageSize)
    }

    var onDrawingChanged: ((UUID, PKDrawing, CGFloat) -> Void)?
    var onUndoStateChanged: (() -> Void)?
    var onPageBecameActive: ((Int, UUID) -> Void)?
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
        backgroundColor = .clear
        clipsToBounds = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 3)

        paperView.apply(style: paperStyle)
        addSubview(paperView)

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
        // paperView -> imageLayerController.canvasLayerView -> translationOverlayView -> canvasView -> selectionHUDView
        imageLayerController.attach(to: self, canvasView: canvasView, above: paperView)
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
        let baseSize = bounds.size.width > 1 ? bounds.size : pageSize
        // Integral pixel-aligned bounds prevent subpixel shimmer/jitter during handwriting
        let rect = CGRect(origin: .zero, size: baseSize).integral
        if paperView.frame != rect {
            paperView.frame = rect
        }
        if imageLayerController.canvasLayerView.frame != rect {
            imageLayerController.canvasLayerView.frame = rect
        }
        if translationOverlayView.frame != rect {
            translationOverlayView.frame = rect
        }

        // Dynamic supersampled PKCanvasView: up to 2.5x, capped at max 4096 pt edge for large A3 pages
        // so PencilKit Metal rasterizes razor-sharp Retina strokes without bloating RAM.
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
        // Both CATiledLayer paperView and supersampled PKCanvasView stay natively crisp at every zoom level;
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

    func loadPage(pageIndex: Int, pageID: UUID, drawingURL: URL) {
        self.pageIndex = pageIndex
        if self.pageID == pageID { return }

        persistCurrentDrawingNow()
        loadPageTask?.cancel()
        shapeSnapCoordinator.clearPendingSnap()

        self.pageID = pageID
        hasUnsavedChanges = false
        pageLoadGeneration += 1
        let expectedGeneration = pageLoadGeneration
        let targetPageSize = pageSize
        let targetMultiplier = canvasScaleMultiplier

        isLoadingDrawing = true
        canvasView.drawing = PKDrawing()
        canvasView.undoManager?.removeAllActions()
        isLoadingDrawing = false

        syncChildFrames()
        onUndoStateChanged?()

        if let documentID, let store {
            imageLayerController.loadPage(
                documentID: documentID,
                metadataURL: store.notebookImagesMetadataURL(documentID: documentID, pageID: pageID),
                imagesDirectoryURL: store.imagesDirectoryURL(for: documentID),
                pageCanvasSize: targetPageSize,
                store: store
            )
        }

        loadPageTask = Task { [weak self] in
            let loadedDrawing = await Task.detached(priority: .userInitiated) {
                let raw = LibraryStore.readDrawing(at: drawingURL)
                return LibraryStore.toSupersampledDrawing(
                    raw,
                    pageSize: targetPageSize,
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
            self.canvasView.drawing = loadedDrawing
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
        onDrawingChanged?(pageID, canvasView.drawing, canvasScaleMultiplier)
        isUpdatingFromCanvas = false
    }

    // MARK: - PKCanvasViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        isActivelyDrawing = true
        onStrokeDidBegin?()
        imageLayerController.deselect()
        // Only focus immediately if switching panes in Split View; avoid mid-stroke SwiftUI state churn
        if toolPickerManager?.activePane != paneSlot {
            requestFocus()
        }
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        isActivelyDrawing = false
        onStrokeDidEnd?()
        requestFocus()
        if let pageID {
            onPageBecameActive?(pageIndex, pageID)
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

private struct NotebookTranslationState {
    let pageID: UUID
    let blocks: [TranslatedTextBlock]
    let backgroundColor: UIColor
    let textColor: UIColor
    var isVisible: Bool
}

/// Single native UIKit `UIScrollView` continuous vertical notebook container.
/// Stacks all notebook pages (including mixed page sizes and custom per-page templates) vertically
/// with 16 pt spacing inside one zoomable `pagesContentView`, handles smooth `0.75x`–`4.0x` zoom,
/// hosts the single top-level `UIPencilInteraction` and stylus hover lock, and virtualizes off-screen pages.
final class NiraNotebookScrollContainerView: UIView, UIScrollViewDelegate {
    let scrollView = NiraDocumentScrollView()
    let pagesContentView = UIView()
    private let addPageButton = UIButton(type: .system)

    /// Single top-level Apple Pencil double-tap interaction owned by the container (strong delegate ref).
    private var pencilDoubleTapCoordinator: PencilDoubleTapCoordinator?
    private let pencilInteraction = UIPencilInteraction()

    weak var toolPickerManager: WorkspaceToolPickerManager?
    weak var store: LibraryStore?
    weak var controller: NotebookCanvasController?
    var paneSlot: EditorPaneSlot = .primary
    var onAddPageAtEnd: (() -> Void)?

    private var documentID: UUID?
    private var pages: [NotebookPageRenderConfig] = []
    private var pencilOnlyMode: Bool = false
    private var scrollMode: DocumentScrollMode = .oneFinger
    private var pendingInitialPageIndex: Int = 0

    private var pageFrames: [CGRect] = []
    private var placeholderViews: [UIView] = []
    private var mountedSlots: [Int: NotebookPageSlotView] = [:]
    private var baseContentSize: CGSize = .zero
    private var activePageIndex: Int = 0
    private var hasAppliedInitialFit: Bool = false
    private var lastBoundsSize: CGSize = .zero
    private var translationState: NotebookTranslationState?

    private let pageSpacing: CGFloat = 16
    private let topPadding: CGFloat = 16
    private let addButtonTopGap: CGFloat = 20
    private let addButtonHeight: CGFloat = 52
    private let bottomPadding: CGFloat = 44

    var isActivelyDrawing: Bool {
        mountedSlots.values.contains { $0.isActivelyDrawing }
    }

    var activeSlotView: NotebookPageSlotView? {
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
        scrollView.minimumZoomScale = 0.75
        scrollView.maximumZoomScale = 4.0
        scrollView.bouncesZoom = true
        scrollView.bounces = true
        scrollView.alwaysBounceVertical = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.decelerationRate = NiraDocumentScrollView.weightedDecelerationRate
        scrollView.delaysContentTouches = false
        scrollView.canCancelContentTouches = true
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.showsVerticalScrollIndicator = true
        scrollView.showsHorizontalScrollIndicator = true
        // Re-apply after setting zoom limits so lazily-created pinchGestureRecognizer also excludes Apple Pencil
        scrollView.configureTouchIsolation()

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
        addPageButton.addTarget(self, action: #selector(handleAddPageTapped), for: .touchUpInside)
        pagesContentView.addSubview(addPageButton)

        // Single top-level Apple Pencil double-tap interaction
        let doubleTapCoordinator = PencilDoubleTapCoordinator { [weak self] in
            self?.toolPickerManager?.handlePencilDoubleTap()
        }
        self.pencilDoubleTapCoordinator = doubleTapCoordinator
        pencilInteraction.delegate = doubleTapCoordinator
        addInteraction(pencilInteraction)

        // Stylus-only hover recognizer to lock 1-finger scroll as Apple Pencil approaches the glass
        let hoverRecognizer = UIHoverGestureRecognizer(target: self, action: #selector(handlePencilHover(_:)))
        hoverRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        addGestureRecognizer(hoverRecognizer)
    }

    @objc private func handlePencilHover(_ recognizer: UIHoverGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            scrollView.setPencilHovering(true)
        case .ended, .cancelled, .failed:
            scrollView.setPencilHovering(false)
        default:
            break
        }
    }

    @objc private func handleAddPageTapped() {
        persistAllMountedDrawingsNow()
        onAddPageAtEnd?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 10, bounds.height > 10 else { return }

        let boundsChanged = abs(lastBoundsSize.width - bounds.width) > 0.5
            || abs(lastBoundsSize.height - bounds.height) > 0.5

        if !hasAppliedInitialFit, !pageFrames.isEmpty {
            hasAppliedInitialFit = true
            lastBoundsSize = bounds.size
            fitWidthToViewport(animated: false)
            if pendingInitialPageIndex > 0 && pendingInitialPageIndex < pageFrames.count {
                scrollToPage(pendingInitialPageIndex, animated: false)
            }
            updateVisiblePages(force: true)
            if let slot = activeSlotView {
                slot.requestFocus()
            }
        } else if boundsChanged {
            lastBoundsSize = bounds.size
            updateZoomLimitsForViewport()
            updateContentInsets()
            updateVisiblePages(force: false)
        }
    }

    // MARK: - Configuration & Sync

    func configure(
        documentID: UUID,
        pages: [NotebookPageRenderConfig],
        initialPageIndex: Int,
        pencilOnlyMode: Bool,
        scrollMode: DocumentScrollMode
    ) {
        let isNewDocument = self.documentID != documentID
        let oldIDs = self.pages.map(\.id)
        let newIDs = pages.map(\.id)
        let idsChanged = oldIDs != newIDs
        let sizesChanged = self.pages.map { $0.style.pageSize } != pages.map { $0.style.pageSize }
        let anyStyleChanged = self.pages != pages
        let policyChanged = self.pencilOnlyMode != pencilOnlyMode || self.scrollMode != scrollMode

        if isNewDocument {
            persistAllMountedDrawingsNow()
            unmountAllSlots()
            translationState = nil
            self.documentID = documentID
            self.pendingInitialPageIndex = max(0, min(initialPageIndex, max(pages.count - 1, 0)))
            self.activePageIndex = self.pendingInitialPageIndex
            self.hasAppliedInitialFit = false
            controller?.syncCurrentPageIndexAsync(self.activePageIndex)
        }

        self.pencilOnlyMode = pencilOnlyMode
        self.scrollMode = scrollMode

        if isNewDocument || policyChanged {
            applyPencilOnlyPolicy()
        }

        if isNewDocument || idsChanged || sizesChanged {
            if !isNewDocument && idsChanged {
                reconcileMountedSlots(oldIDs: oldIDs, newIDs: newIDs)
            }
            self.pages = pages
            rebuildPageLayoutPreservingViewport()
            if !isNewDocument {
                updateVisiblePages(force: true)
            } else if bounds.width > 10 && bounds.height > 10 {
                hasAppliedInitialFit = true
                lastBoundsSize = bounds.size
                fitWidthToViewport(animated: false)
                if pendingInitialPageIndex > 0 && pendingInitialPageIndex < pageFrames.count {
                    scrollToPage(pendingInitialPageIndex, animated: false)
                }
                updateVisiblePages(force: true)
                activeSlotView?.requestFocus()
            }
        } else if anyStyleChanged {
            self.pages = pages
            for (idx, cfg) in pages.enumerated() {
                if idx < placeholderViews.count {
                    placeholderViews[idx].backgroundColor = cfg.style.paperColor.uiColor
                }
                if let slot = mountedSlots[idx] {
                    slot.paperStyle = cfg.style
                }
            }
        }
    }

    private func applyPencilOnlyPolicy() {
        scrollView.updateScrollPolicy(pencilOnly: pencilOnlyMode, scrollMode: scrollMode)
        for slot in mountedSlots.values {
            slot.setPencilOnly(pencilOnlyMode)
        }
    }

    private func reconcileMountedSlots(oldIDs: [UUID], newIDs: [UUID]) {
        var newIndexByID: [UUID: Int] = [:]
        for (idx, id) in newIDs.enumerated() {
            newIndexByID[id] = idx
        }

        var remapped: [Int: NotebookPageSlotView] = [:]
        for (_, slot) in mountedSlots {
            if let pid = slot.pageID, let newIdx = newIndexByID[pid] {
                remapped[newIdx] = slot
            } else {
                slot.persistCurrentDrawingNow()
                slot.cancelPendingWork()
                toolPickerManager?.unregisterCanvas(slot.canvasView)
                slot.removeFromSuperview()
            }
        }
        mountedSlots = remapped
    }

    private func rebuildPageLayoutPreservingViewport() {
        // Rebuild placeholder views count
        while placeholderViews.count > pages.count {
            placeholderViews.removeLast().removeFromSuperview()
        }
        while placeholderViews.count < pages.count {
            let v = UIView()
            v.backgroundColor = .white
            v.layer.cornerRadius = 4
            v.layer.shadowColor = UIColor.black.cgColor
            v.layer.shadowOpacity = 0.12
            v.layer.shadowRadius = 8
            v.layer.shadowOffset = CGSize(width: 0, height: 3)
            v.isUserInteractionEnabled = false
            pagesContentView.insertSubview(v, at: 0)
            placeholderViews.append(v)
        }

        let maxPageWidth = pages.map { $0.style.pageSize.width }.max() ?? PageSizePreset.a4.size(for: .portrait).width
        let contentWidth = ceil(max(maxPageWidth, 320))
        var frames: [CGRect] = []
        frames.reserveCapacity(pages.count)

        var y = topPadding
        for (i, cfg) in pages.enumerated() {
            let pSize = cfg.style.pageSize
            let x = ((contentWidth - pSize.width) * 0.5).rounded()
            let frame = CGRect(x: x, y: y.rounded(), width: pSize.width, height: pSize.height).integral
            frames.append(frame)
            placeholderViews[i].frame = frame
            placeholderViews[i].backgroundColor = cfg.style.paperColor.uiColor
            y = frame.maxY
            if i < pages.count - 1 {
                y += pageSpacing
            }
        }
        pageFrames = frames

        let buttonWidth = min(maxPageWidth * 0.55, 340).rounded()
        addPageButton.frame = CGRect(
            x: ((contentWidth - buttonWidth) * 0.5).rounded(),
            y: (y + addButtonTopGap).rounded(),
            width: buttonWidth,
            height: addButtonHeight
        ).integral
        pagesContentView.bringSubviewToFront(addPageButton)

        let totalHeight = ceil(y + addButtonTopGap + addButtonHeight + bottomPadding)
        baseContentSize = CGSize(width: contentWidth, height: totalHeight)

        // Update pagesContentView bounds/center & scrollView.contentSize WITHOUT altering zoomScale or contentOffset
        let currentZoom = max(scrollView.zoomScale, 0.01)
        pagesContentView.bounds = CGRect(origin: .zero, size: baseContentSize).integral
        pagesContentView.center = CGPoint(
            x: (baseContentSize.width * currentZoom * 0.5).rounded(),
            y: (baseContentSize.height * currentZoom * 0.5).rounded()
        )
        scrollView.contentSize = CGSize(
            width: (baseContentSize.width * currentZoom).rounded(),
            height: (baseContentSize.height * currentZoom).rounded()
        )

        for (idx, slot) in mountedSlots where idx < pageFrames.count && idx < pages.count {
            slot.frame = pageFrames[idx]
            slot.paperStyle = pages[idx].style
        }

        updateZoomLimitsForViewport()
        updateContentInsets()
    }

    // MARK: - Zoom & Centering

    private func computeMinZoomScale() -> CGFloat {
        guard bounds.width > 10, baseContentSize.width > 0 else { return 0.75 }
        let fitWidth = max((bounds.width - 32) / baseContentSize.width, 0.30)
        // Standard full-screen min zoom is 0.75; allow smaller in narrow Split View panes or A3 pages so full width fits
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

    // MARK: - Windowed Virtualization (±1 around visible pages)

    private func updateVisiblePages(force: Bool) {
        guard !pageFrames.isEmpty, let documentID, let store else { return }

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
            if frame.maxY >= visibleTop - 120 && frame.minY <= visibleBottom + 120 {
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

        // Unmount slots outside the ±1 window
        for (idx, slot) in mountedSlots where !desiredIndices.contains(idx) {
            slot.persistCurrentDrawingNow()
            slot.cancelPendingWork()
            toolPickerManager?.unregisterCanvas(slot.canvasView)
            slot.removeFromSuperview()
            mountedSlots.removeValue(forKey: idx)
        }

        // Mount slots newly inside the ±1 window
        for idx in mountStart...mountEnd where idx < pages.count {
            let cfg = pages[idx]
            let pid = cfg.id
            if let existing = mountedSlots[idx] {
                if force || existing.pageID != pid || existing.paperStyle != cfg.style {
                    existing.frame = pageFrames[idx]
                    existing.paperStyle = cfg.style
                    existing.loadPage(
                        pageIndex: idx,
                        pageID: pid,
                        drawingURL: store.notebookDrawingURL(documentID: documentID, pageID: pid)
                    )
                    applyTranslationOverlay(to: existing)
                }
            } else {
                let slot = NotebookPageSlotView(frame: pageFrames[idx])
                slot.documentID = documentID
                slot.store = store
                slot.paneSlot = paneSlot
                slot.toolPickerManager = toolPickerManager
                slot.paperStyle = cfg.style
                slot.setPencilOnly(pencilOnlyMode)

                slot.onDrawingChanged = { [weak self] pageID, drawing, scale in
                    self?.store?.saveNotebookDrawing(
                        drawing,
                        documentID: documentID,
                        pageID: pageID,
                        canvasScale: scale
                    )
                }
                slot.onUndoStateChanged = { [weak self] in
                    self?.controller?.refreshUndoState()
                }
                slot.onPageBecameActive = { [weak self] activeIdx, _ in
                    self?.setActivePageIndex(activeIdx)
                }
                slot.onStrokeDidBegin = { [weak self] in
                    self?.scrollView.setPencilStrokeActive(true)
                }
                slot.onStrokeDidEnd = { [weak self] in
                    self?.scrollView.setPencilStrokeActive(false)
                }

                pagesContentView.addSubview(slot)
                pagesContentView.bringSubviewToFront(addPageButton)
                mountedSlots[idx] = slot

                toolPickerManager?.registerCanvas(slot.canvasView, widthScale: slot.canvasScaleMultiplier)
                slot.loadPage(
                    pageIndex: idx,
                    pageID: pid,
                    drawingURL: store.notebookDrawingURL(documentID: documentID, pageID: pid)
                )
                slot.applyZoomCrispness(scale: scrollView.zoomScale)
                applyTranslationOverlay(to: slot)
            }
        }

        setActivePageIndex(bestIndex)
    }

    private func setActivePageIndex(_ index: Int) {
        let clamped = min(max(index, 0), max(pages.count - 1, 0))
        guard activePageIndex != clamped else { return }
        activePageIndex = clamped
        controller?.syncCurrentPageIndexAsync(clamped)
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

    func scrollToPage(id: UUID, animated: Bool) {
        guard let idx = pages.firstIndex(where: { $0.id == id }) else { return }
        scrollToPage(idx, animated: animated)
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
        scrollView.cancelPendingLockTimers()
        pencilInteraction.isEnabled = false
        persistAllMountedDrawingsNow()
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
        pageID: UUID,
        blocks: [TranslatedTextBlock],
        backgroundColor: UIColor,
        textColor: UIColor,
        visible: Bool
    ) {
        translationState = NotebookTranslationState(
            pageID: pageID,
            blocks: blocks,
            backgroundColor: backgroundColor,
            textColor: textColor,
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

    private func applyTranslationOverlay(to slot: NotebookPageSlotView) {
        if let state = translationState, slot.pageID == state.pageID {
            slot.translationOverlayView.configure(
                blocks: state.blocks,
                backgroundColor: state.backgroundColor,
                textColor: state.textColor,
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

/// Native single-`UIScrollView` continuous vertical notebook canvas supporting per-page sizes & templates.
struct NotebookCanvasView: UIViewRepresentable {
    let documentID: UUID
    let pages: [NotebookPageRenderConfig]
    let initialPageIndex: Int
    let pencilOnlyMode: Bool
    let scrollMode: DocumentScrollMode
    let paneSlot: EditorPaneSlot
    let toolPickerManager: WorkspaceToolPickerManager
    let store: LibraryStore
    let controller: NotebookCanvasController
    let onAddPageAtEnd: () -> Void

    func makeUIView(context: Context) -> NiraNotebookScrollContainerView {
        let container = NiraNotebookScrollContainerView()
        container.paneSlot = paneSlot
        container.toolPickerManager = toolPickerManager
        container.store = store
        container.controller = controller
        container.onAddPageAtEnd = onAddPageAtEnd

        controller.containerView = container
        toolPickerManager.registerUndoRedoHandlers(
            for: paneSlot,
            undo: { [weak controller] in controller?.undo() },
            redo: { [weak controller] in controller?.redo() }
        )
        toolPickerManager.registerInsertImagesHandler(for: paneSlot) { [weak controller] images in
            controller?.insertImages(images)
        }

        container.configure(
            documentID: documentID,
            pages: pages,
            initialPageIndex: initialPageIndex,
            pencilOnlyMode: pencilOnlyMode,
            scrollMode: scrollMode
        )
        return container
    }

    func updateUIView(_ uiView: NiraNotebookScrollContainerView, context: Context) {
        // Never interrupt or re-layout an active stroke while Apple Pencil is touching the screen
        guard !uiView.isActivelyDrawing else { return }

        controller.containerView = uiView
        uiView.paneSlot = paneSlot
        uiView.toolPickerManager = toolPickerManager
        uiView.store = store
        uiView.controller = controller
        uiView.onAddPageAtEnd = onAddPageAtEnd

        toolPickerManager.registerUndoRedoHandlers(
            for: paneSlot,
            undo: { [weak controller] in controller?.undo() },
            redo: { [weak controller] in controller?.redo() }
        )
        toolPickerManager.registerInsertImagesHandler(for: paneSlot) { [weak controller] images in
            controller?.insertImages(images)
        }

        // Never touches zoomScale or contentOffset on SwiftUI state refreshes
        uiView.configure(
            documentID: documentID,
            pages: pages,
            initialPageIndex: initialPageIndex,
            pencilOnlyMode: pencilOnlyMode,
            scrollMode: scrollMode
        )
    }

    static func dismantleUIView(_ uiView: NiraNotebookScrollContainerView, coordinator: ()) {
        uiView.cancelAndTeardown()
    }
}
