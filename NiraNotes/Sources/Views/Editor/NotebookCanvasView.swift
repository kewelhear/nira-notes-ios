import Observation
import PencilKit
import SwiftUI
import UIKit

private final class WeakNotebookPageBox {
    weak var container: NiraNotebookPageView?
    init(_ container: NiraNotebookPageView) {
        self.container = container
    }
}

@MainActor
@Observable
final class NotebookCanvasController {
    var canUndo: Bool = false
    var canRedo: Bool = false

    @ObservationIgnored private var pageContainers: [UUID: WeakNotebookPageBox] = [:]
    @ObservationIgnored var activePageID: UUID? {
        didSet {
            if oldValue != activePageID {
                refreshUndoState()
            }
        }
    }

    private var activeContainer: NiraNotebookPageView? {
        cleanupDeadContainers()
        if let activePageID, let box = pageContainers[activePageID]?.container {
            return box
        }
        return pageContainers.values.compactMap(\.container).first
    }

    fileprivate func register(_ container: NiraNotebookPageView, for pageID: UUID) {
        if pageContainers[pageID]?.container === container {
            return
        }
        cleanupDeadContainers()
        pageContainers[pageID] = WeakNotebookPageBox(container)
        if activePageID == nil {
            activePageID = pageID
        }
        if activePageID == pageID {
            refreshUndoState()
        }
    }

    fileprivate func unregister(pageID: UUID, container: NiraNotebookPageView) {
        if pageContainers[pageID]?.container === container {
            pageContainers.removeValue(forKey: pageID)
        }
    }

    func undo() {
        guard let target = activeContainer else { return }
        target.requestFocus()
        target.canvasView.undoManager?.undo()
        target.markDirtyAndPersistNow()
        refreshUndoState()
    }

    func redo() {
        guard let target = activeContainer else { return }
        target.requestFocus()
        target.canvasView.undoManager?.redo()
        target.markDirtyAndPersistNow()
        refreshUndoState()
    }

    func clearPage() {
        guard let target = activeContainer else { return }
        guard !target.canvasView.drawing.strokes.isEmpty else { return }
        target.canvasView.drawing = PKDrawing()
        target.markDirtyAndPersistNow()
        refreshUndoState()
    }

    func requestFocus() {
        activeContainer?.requestFocus()
    }

    func saveNow() {
        cleanupDeadContainers()
        for box in pageContainers.values {
            box.container?.persistCurrentDrawingNow()
        }
    }

    func insertImages(_ images: [UIImage]) {
        activeContainer?.insertImages(images)
    }

    func captureViewportSnapshot() -> UIImage? {
        guard let target = activeContainer else { return nil }
        return PageSnapshotRenderer.captureView(target)
    }

    func refreshUndoState() {
        let target = activeContainer
        let undoManager = target?.canvasView.undoManager
        let newCanUndo = undoManager?.canUndo ?? false
        let newCanRedo = undoManager?.canRedo ?? false
        let manager = target?.toolPickerManager
        let slot = target?.paneSlot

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

    private func cleanupDeadContainers() {
        pageContainers = pageContainers.filter { $0.value.container != nil }
    }
}

/// Single page canvas embedded inside the continuous vertical scroll notebook feed.
/// Disables internal `PKCanvasView` scrolling so the outer vertical `ScrollView` scrolls smoothly at 120 FPS,
/// while leveraging `PKCanvasView`'s native vector `zoomScale` (`bounds.width / pageSize.width`) for crisp Retina ink
/// in canonical `pageSize` coordinates (100% compatible with PDF export and previously saved drawings).
final class NiraNotebookPageView: UIView, PKCanvasViewDelegate {
    let canvasView = PKCanvasView()
    let paperView = PaperTemplateUIView()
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

    var pageSize: CGSize = PageOrientation.portrait.pageSize {
        didSet {
            if abs(oldValue.width - pageSize.width) > 0.5 || abs(oldValue.height - pageSize.height) > 0.5 {
                paperView.pageSize = pageSize
                imageLayerController.updatePageCanvasSize(pageSize)
                syncScaleToBounds(force: true)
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
    var onPageBecameActive: ((UUID) -> Void)?

    private(set) var currentPageID: UUID?
    private var isLoadingDrawing = false
    private var isUpdatingFromCanvas = false
    private var hasUnsavedChanges = false
    private var lastBoundsSize: CGSize = .zero
    private var lastAppliedScale: CGFloat = -1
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
        backgroundColor = .clear
        clipsToBounds = false

        canvasView.translatesAutoresizingMaskIntoConstraints = false
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        // Always force .light so black and dark inks render in true colors regardless of iPadOS Dark Mode
        canvasView.overrideUserInterfaceStyle = .light
        // Outer SwiftUI ScrollView owns continuous vertical scrolling to prevent nested scroll conflicts
        canvasView.isScrollEnabled = false
        canvasView.showsVerticalScrollIndicator = false
        canvasView.showsHorizontalScrollIndicator = false
        canvasView.bounces = false
        canvasView.bouncesZoom = false
        canvasView.delegate = self

        let focusRecognizer = PassiveFocusGestureRecognizer { [weak self] in
            guard let self else { return }
            self.requestFocus()
            if let pageID = self.currentPageID {
                self.onPageBecameActive?(pageID)
            }
        }
        canvasView.addGestureRecognizer(focusRecognizer)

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

        imageLayerController.attach(to: self, canvasView: canvasView, above: paperView)
        shapeSnapCoordinator.attach(to: canvasView, toolPickerManager: toolPickerManager)
        laserOverlayController.attach(to: canvasView)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let manager = self.toolPickerManager else { return }
            manager.registerCanvas(self.canvasView)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 10, bounds.height > 10 else { return }

        if abs(lastBoundsSize.width - bounds.width) > 0.5 || abs(lastBoundsSize.height - bounds.height) > 0.5 {
            lastBoundsSize = bounds.size
            syncScaleToBounds(force: false)
        }
    }

    func syncScaleToBounds(force: Bool) {
        guard bounds.width > 10, bounds.height > 10,
              pageSize.width > 0, pageSize.height > 0 else { return }

        let targetScale = bounds.width / pageSize.width
        guard force || abs(lastAppliedScale - targetScale) > 0.001 else { return }
        lastAppliedScale = targetScale

        if abs(canvasView.minimumZoomScale - targetScale) > 0.0005 {
            canvasView.minimumZoomScale = targetScale
        }
        if abs(canvasView.maximumZoomScale - targetScale) > 0.0005 {
            canvasView.maximumZoomScale = targetScale
        }
        if abs(canvasView.zoomScale - targetScale) > 0.0005 {
            canvasView.setZoomScale(targetScale, animated: false)
        }

        let scaledSize = CGSize(width: pageSize.width * targetScale, height: pageSize.height * targetScale)
        if abs(canvasView.contentSize.width - scaledSize.width) > 0.5
            || abs(canvasView.contentSize.height - scaledSize.height) > 0.5 {
            canvasView.contentSize = scaledSize
        }
        if canvasView.contentOffset != .zero {
            canvasView.setContentOffset(.zero, animated: false)
        }

        let paperFrame = CGRect(origin: .zero, size: scaledSize)
        if abs(paperView.frame.width - paperFrame.width) > 0.5
            || abs(paperView.frame.height - paperFrame.height) > 0.5 {
            paperView.frame = paperFrame
            paperView.setNeedsDisplay()
        }

        imageLayerController.syncLayout()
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
        syncScaleToBounds(force: true)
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

    private func ensurePaperAtBack() {
        if canvasView.subviews.first !== paperView {
            canvasView.sendSubviewToBack(paperView)
        }
        imageLayerController.ensureLayerOrder()
    }

    // MARK: - PKCanvasViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        requestFocus()
        imageLayerController.deselect()
        if let pageID = currentPageID {
            onPageBecameActive?(pageID)
        }
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoadingDrawing, !isUpdatingFromCanvas else { return }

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
        onUndoStateChanged?()
        scheduleDebouncedSave()
    }
}

/// Live interactive PencilKit canvas for an active/adjacent notebook page in the vertical feed.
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
    let onPageBecameActive: (UUID) -> Void
    let saveDrawing: (UUID, PKDrawing) -> Void

    func makeUIView(context: Context) -> NiraNotebookPageView {
        let container = NiraNotebookPageView()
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
        container.onPageBecameActive = { pageID in
            onPageBecameActive(pageID)
        }

        controller.register(container, for: pageID)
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

    func updateUIView(_ uiView: NiraNotebookPageView, context: Context) {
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
        uiView.onPageBecameActive = { pageID in
            onPageBecameActive(pageID)
        }

        controller.register(uiView, for: pageID)
        toolPickerManager.registerUndoRedoHandlers(
            for: paneSlot,
            undo: { [weak controller] in controller?.undo() },
            redo: { [weak controller] in controller?.redo() }
        )
        toolPickerManager.registerInsertImagesHandler(for: paneSlot) { [weak controller] images in
            controller?.insertImages(images)
        }

        if uiView.currentPageID != pageID {
            uiView.loadPage(pageID: pageID, drawingURL: drawingURL)
        }
    }

    static func dismantleUIView(_ uiView: NiraNotebookPageView, coordinator: ()) {
        let oldID = uiView.currentPageID
        uiView.persistCurrentDrawingNow()
        uiView.cancelPendingWork()
        uiView.toolPickerManager?.unregisterCanvas(uiView.canvasView)
        if let oldID {
            // Weak box automatically cleans up; explicit unregister keeps dictionary compact
            _ = oldID
        }
    }
}

/// Lightweight off-screen page preview used for distant notebook pages (`abs(index - activeIndex) > 1`)
/// so notebooks with dozens of pages stay silky smooth with zero Main Thread stalls.
struct StaticNotebookPagePreviewView: View {
    let document: NoteDocument
    let pageID: UUID
    let store: LibraryStore

    @State private var renderedImage: UIImage?

    var body: some View {
        ZStack {
            if let image = renderedImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                PaperPreviewView(
                    paperColor: document.paperColor,
                    paperTemplate: document.paperTemplate,
                    orientation: document.pageOrientation,
                    cornerRadius: 6
                )
            }
        }
        .task(id: "\(pageID.uuidString)-\(document.paperTemplate.rawValue)-\(document.paperColor.rawValue)") {
            renderedImage = await PageSnapshotRenderer.renderNotebookPage(
                document: document,
                pageID: pageID,
                store: store,
                scale: 1.0
            )
        }
    }
}
