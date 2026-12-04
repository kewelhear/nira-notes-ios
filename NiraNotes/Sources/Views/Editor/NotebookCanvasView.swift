import Observation
import PencilKit
import SwiftUI
import UIKit

@MainActor
@Observable
final class NotebookCanvasController {
    var canUndo: Bool = false
    var canRedo: Bool = false

    @ObservationIgnored fileprivate weak var containerView: NiraNotebookContainerView?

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

    func clearPage() {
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

    func saveNow() {
        containerView?.persistCurrentDrawingNow()
    }

    func insertImages(_ images: [UIImage]) {
        containerView?.insertImages(images)
    }

    func captureViewportSnapshot() -> UIImage? {
        guard let containerView else { return nil }
        return PageSnapshotRenderer.captureView(containerView)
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

final class NiraNotebookContainerView: UIView, PKCanvasViewDelegate {
    let canvasView = PKCanvasView()
    let paperView = PaperTemplateUIView()
    let imageLayerController = PageImageLayerController()
    let shapeSnapCoordinator = DrawHoldShapeCoordinator()

    weak var toolPickerManager: WorkspaceToolPickerManager? {
        didSet {
            shapeSnapCoordinator.updateToolPickerManager(toolPickerManager)
        }
    }
    weak var store: LibraryStore?
    var documentID: UUID?
    var paneSlot: EditorPaneSlot = .primary

    var pageSize: CGSize = PageOrientation.portrait.pageSize {
        didSet {
            if abs(oldValue.width - pageSize.width) > 0.5 || abs(oldValue.height - pageSize.height) > 0.5 {
                paperView.pageSize = pageSize
                imageLayerController.updatePageCanvasSize(pageSize)
                configureCanvasSize()
            }
        }
    }

    var paperColor: PaperColor = .white {
        didSet {
            if oldValue != paperColor {
                paperView.paperColor = paperColor
            }
        }
    }

    var paperTemplate: PaperTemplate = .lined {
        didSet {
            if oldValue != paperTemplate {
                paperView.paperTemplate = paperTemplate
            }
        }
    }

    var onDrawingChanged: ((UUID, PKDrawing) -> Void)?
    var onUndoStateChanged: (() -> Void)?

    private(set) var currentPageID: UUID?
    private var isLoadingDrawing = false
    private var isUpdatingFromCanvas = false
    private var hasUnsavedChanges = false
    private var hasAppliedInitialFit = false
    private var lastBoundsSize: CGSize = .zero
    private var lastAppliedPaperFrame: CGRect = .zero
    private var pendingSaveWorkItem: DispatchWorkItem?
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
        canvasView.minimumZoomScale = 0.5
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

        paperView.pageSize = pageSize
        paperView.paperColor = paperColor
        paperView.paperTemplate = paperTemplate
        canvasView.insertSubview(paperView, at: 0)

        // Interactive placed/scanned images layer (between paper background and PencilKit ink)
        imageLayerController.attach(to: self, canvasView: canvasView, above: paperView)

        // Draw & Hold automatic shape snap (Line, Circle/Ellipse, Rectangle/Square, Triangle)
        shapeSnapCoordinator.attach(to: canvasView, toolPickerManager: toolPickerManager)

        configureCanvasSize()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let manager = self.toolPickerManager else { return }
            manager.registerCanvas(self.canvasView)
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
        } else if abs(lastBoundsSize.width - bounds.width) > 0.5 || abs(lastBoundsSize.height - bounds.height) > 0.5 {
            lastBoundsSize = bounds.size
            syncPaperViewLayout()
            updateContentInsets()
            imageLayerController.syncLayout()
        }
    }

    func cancelPendingWork() {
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

    func loadPage(pageID: UUID, drawingURL: URL) {
        if currentPageID == pageID { return }

        persistCurrentDrawingNow()
        loadPageTask?.cancel()
        shapeSnapCoordinator.clearPendingSnap()

        currentPageID = pageID
        hasUnsavedChanges = false
        pageLoadGeneration += 1
        let expectedGeneration = pageLoadGeneration

        isLoadingDrawing = true
        canvasView.drawing = PKDrawing()
        canvasView.undoManager?.removeAllActions()
        isLoadingDrawing = false

        ensurePaperAtBack()
        syncPaperViewLayout()
        onUndoStateChanged?()

        if let documentID, let store {
            imageLayerController.loadPage(
                documentID: documentID,
                metadataURL: store.notebookImagesMetadataURL(documentID: documentID, pageID: pageID),
                imagesDirectoryURL: store.imagesDirectoryURL(for: documentID),
                pageCanvasSize: pageSize,
                store: store
            )
        }

        // Read saved PencilKit drawing off the Main Thread so opening/turning pages never stalls UI
        loadPageTask = Task { [weak self] in
            let loadedDrawing = await Task.detached(priority: .userInitiated) {
                LibraryStore.readDrawing(at: drawingURL)
            }.value

            guard let self,
                  !Task.isCancelled,
                  self.pageLoadGeneration == expectedGeneration,
                  self.currentPageID == pageID else {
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

    func setPencilOnly(_ pencilOnly: Bool) {
        let targetPolicy: PKCanvasViewDrawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        if canvasView.drawingPolicy != targetPolicy {
            canvasView.drawingPolicy = targetPolicy
        }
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
        guard hasUnsavedChanges, let pageID = currentPageID else { return }
        hasUnsavedChanges = false
        isUpdatingFromCanvas = true
        onDrawingChanged?(pageID, canvasView.drawing)
        isUpdatingFromCanvas = false
    }

    func fitPageToViewport(animated: Bool) {
        guard bounds.width > 0, bounds.height > 0,
              pageSize.width > 0, pageSize.height > 0 else { return }
        let horizontalPadding: CGFloat = 32
        let verticalPadding: CGFloat = 32
        let availableWidth = max(bounds.width - horizontalPadding, 80)
        let availableHeight = max(bounds.height - verticalPadding, 80)

        let widthScale = availableWidth / pageSize.width
        let heightScale = availableHeight / pageSize.height
        let targetScale = min(max(min(widthScale, heightScale), canvasView.minimumZoomScale), 1.35)

        if abs(canvasView.zoomScale - targetScale) > 0.001 {
            canvasView.setZoomScale(targetScale, animated: animated)
        }
        syncPaperViewLayout()
        updateContentInsets()
        imageLayerController.syncLayout()
    }

    private func configureCanvasSize() {
        let targetSize = CGSize(
            width: pageSize.width * canvasView.zoomScale,
            height: pageSize.height * canvasView.zoomScale
        )
        if abs(canvasView.contentSize.width - targetSize.width) > 0.5
            || abs(canvasView.contentSize.height - targetSize.height) > 0.5 {
            canvasView.contentSize = targetSize
        }
        syncPaperViewLayout()
        updateContentInsets()
        imageLayerController.syncLayout()
    }

    private func ensurePaperAtBack() {
        if canvasView.subviews.first !== paperView {
            canvasView.sendSubviewToBack(paperView)
        }
        imageLayerController.ensureLayerOrder()
    }

    private func syncPaperViewLayout() {
        let scale = canvasView.zoomScale
        let targetFrame = CGRect(
            x: 0,
            y: 0,
            width: pageSize.width * scale,
            height: pageSize.height * scale
        )
        if abs(lastAppliedPaperFrame.width - targetFrame.width) > 0.5
            || abs(lastAppliedPaperFrame.height - targetFrame.height) > 0.5 {
            lastAppliedPaperFrame = targetFrame
            paperView.frame = targetFrame
            paperView.setNeedsDisplay()
        }
    }

    private func updateContentInsets() {
        let scaledWidth = pageSize.width * canvasView.zoomScale
        let scaledHeight = pageSize.height * canvasView.zoomScale

        let horizontalInset = max((bounds.width - scaledWidth) * 0.5, 16)
        let topInset = max((bounds.height - scaledHeight) * 0.5, 20)
        let bottomInset = max(topInset, 36)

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

    // MARK: - PKCanvasViewDelegate / UIScrollViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        requestFocus()
        imageLayerController.deselect()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoadingDrawing, !isUpdatingFromCanvas else { return }

        // If user held tip steady for ~0.45s, replace raw stroke with snapped geometric PKStroke
        isUpdatingFromCanvas = true
        _ = shapeSnapCoordinator.applyPendingSnapIfNeeded(on: canvasView)
        isUpdatingFromCanvas = false

        hasUnsavedChanges = true
        onUndoStateChanged?()
        scheduleDebouncedSave()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        imageLayerController.syncLayout()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        syncPaperViewLayout()
        updateContentInsets()
        imageLayerController.syncLayout()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        syncPaperViewLayout()
        paperView.setNeedsDisplay()
        updateContentInsets()
        imageLayerController.syncLayout()
    }
}

struct NotebookCanvasView: UIViewRepresentable {
    let documentID: UUID
    let pageID: UUID
    let drawingURL: URL
    let paperColor: PaperColor
    let paperTemplate: PaperTemplate
    let orientation: PageOrientation
    let pencilOnlyMode: Bool
    let paneSlot: EditorPaneSlot
    let toolPickerManager: WorkspaceToolPickerManager
    let store: LibraryStore
    let controller: NotebookCanvasController
    let saveDrawing: (UUID, PKDrawing) -> Void

    func makeUIView(context: Context) -> NiraNotebookContainerView {
        let container = NiraNotebookContainerView()
        container.documentID = documentID
        container.store = store
        container.paneSlot = paneSlot
        container.toolPickerManager = toolPickerManager
        container.pageSize = orientation.pageSize
        container.paperColor = paperColor
        container.paperTemplate = paperTemplate
        container.setPencilOnly(pencilOnlyMode)

        container.onDrawingChanged = { pageID, drawing in
            saveDrawing(pageID, drawing)
        }
        container.onUndoStateChanged = { [weak controller] in
            controller?.refreshUndoState()
        }

        controller.containerView = container
        toolPickerManager.registerCanvas(container.canvasView)
        toolPickerManager.registerUndoRedoHandlers(
            for: paneSlot,
            undo: { [weak controller] in controller?.undo() },
            redo: { [weak controller] in controller?.redo() }
        )
        toolPickerManager.registerInsertImagesHandler(for: paneSlot) { [weak controller] images in
            controller?.insertImages(images)
        }
        container.loadPage(pageID: pageID, drawingURL: drawingURL)
        return container
    }

    func updateUIView(_ uiView: NiraNotebookContainerView, context: Context) {
        controller.containerView = uiView
        uiView.documentID = documentID
        uiView.store = store
        uiView.paneSlot = paneSlot
        uiView.toolPickerManager = toolPickerManager
        uiView.pageSize = orientation.pageSize
        uiView.paperColor = paperColor
        uiView.paperTemplate = paperTemplate
        uiView.setPencilOnly(pencilOnlyMode)

        uiView.onDrawingChanged = { pageID, drawing in
            saveDrawing(pageID, drawing)
        }
        uiView.onUndoStateChanged = { [weak controller] in
            controller?.refreshUndoState()
        }

        toolPickerManager.registerUndoRedoHandlers(
            for: paneSlot,
            undo: { [weak controller] in controller?.undo() },
            redo: { [weak controller] in controller?.redo() }
        )
        toolPickerManager.registerInsertImagesHandler(for: paneSlot) { [weak controller] images in
            controller?.insertImages(images)
        }

        // Never overwrite canvasView.drawing unless the page actually changed
        if uiView.currentPageID != pageID {
            uiView.loadPage(pageID: pageID, drawingURL: drawingURL)
        }
    }

    static func dismantleUIView(_ uiView: NiraNotebookContainerView, coordinator: ()) {
        uiView.persistCurrentDrawingNow()
        uiView.cancelPendingWork()
        uiView.toolPickerManager?.unregisterCanvas(uiView.canvasView)
    }
}
