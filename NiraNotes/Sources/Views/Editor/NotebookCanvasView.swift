import Observation
import PencilKit
import SwiftUI
import UIKit

@MainActor
@Observable
final class NotebookCanvasController {
    var canUndo: Bool = false
    var canRedo: Bool = false

    fileprivate weak var containerView: NiraNotebookContainerView?

    func undo() {
        containerView?.requestFocus()
        containerView?.canvasView.undoManager?.undo()
        containerView?.persistCurrentDrawing()
        refreshUndoState()
    }

    func redo() {
        containerView?.requestFocus()
        containerView?.canvasView.undoManager?.redo()
        containerView?.persistCurrentDrawing()
        refreshUndoState()
    }

    func clearPage() {
        guard let canvasView = containerView?.canvasView else { return }
        let previousDrawing = canvasView.drawing
        guard !previousDrawing.strokes.isEmpty else { return }
        canvasView.drawing = PKDrawing()
        containerView?.persistCurrentDrawing()
        refreshUndoState()
    }

    func resetZoom() {
        containerView?.fitPageToViewport(animated: true)
    }

    func requestFocus() {
        containerView?.requestFocus()
    }

    func saveNow() {
        containerView?.persistCurrentDrawing()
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

final class NiraNotebookContainerView: UIView, PKCanvasViewDelegate {
    let canvasView = PKCanvasView()
    let paperView = PaperTemplateUIView()

    weak var toolPickerManager: WorkspaceToolPickerManager?
    var paneSlot: EditorPaneSlot = .primary

    var pageSize: CGSize = PageOrientation.portrait.pageSize {
        didSet {
            if oldValue != pageSize {
                paperView.pageSize = pageSize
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
    private var hasAppliedInitialFit = false
    private var lastBoundsSize: CGSize = .zero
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

        let screenScale = UIScreen.main.scale

        canvasView.translatesAutoresizingMaskIntoConstraints = false
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        // Always force .light so black and dark inks render in their true colors even when iPadOS is in Dark Mode
        canvasView.overrideUserInterfaceStyle = .light
        canvasView.contentScaleFactor = screenScale
        canvasView.layer.contentsScale = screenScale
        canvasView.layer.shouldRasterize = false
        canvasView.alwaysBounceVertical = true
        canvasView.alwaysBounceHorizontal = true
        canvasView.minimumZoomScale = 0.5
        canvasView.maximumZoomScale = 4.0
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
        paperView.contentScaleFactor = screenScale
        paperView.layer.contentsScale = screenScale
        paperView.layer.shouldRasterize = false
        canvasView.insertSubview(paperView, at: 0)

        configureCanvasSize()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        applySharpnessScale()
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
        } else if lastBoundsSize != bounds.size {
            lastBoundsSize = bounds.size
            syncPaperViewLayout()
            updateContentInsets()
        } else {
            syncPaperViewLayout()
            updateContentInsets()
        }
    }

    func requestFocus() {
        toolPickerManager?.focus(canvas: canvasView, in: paneSlot)
    }

    func loadPage(pageID: UUID, drawing: PKDrawing) {
        if currentPageID == pageID { return }

        persistCurrentDrawing()

        currentPageID = pageID
        isLoadingDrawing = true
        canvasView.drawing = drawing
        canvasView.undoManager?.removeAllActions()
        isLoadingDrawing = false

        syncPaperViewLayout()
        applySharpnessScale()
        onUndoStateChanged?()
    }

    func setPencilOnly(_ pencilOnly: Bool) {
        let targetPolicy: PKCanvasViewDrawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        if canvasView.drawingPolicy != targetPolicy {
            canvasView.drawingPolicy = targetPolicy
        }
    }

    func persistCurrentDrawing() {
        guard let pageID = currentPageID else { return }
        onDrawingChanged?(pageID, canvasView.drawing)
    }

    func fitPageToViewport(animated: Bool) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let horizontalPadding: CGFloat = 32
        let verticalPadding: CGFloat = 32
        let availableWidth = max(bounds.width - horizontalPadding, 80)
        let availableHeight = max(bounds.height - verticalPadding, 80)

        let widthScale = availableWidth / pageSize.width
        let heightScale = availableHeight / pageSize.height
        let targetScale = min(max(min(widthScale, heightScale), canvasView.minimumZoomScale), 1.35)

        canvasView.setZoomScale(targetScale, animated: animated)
        syncPaperViewLayout()
        applySharpnessScale()
        updateContentInsets()
    }

    private func configureCanvasSize() {
        canvasView.contentSize = CGSize(
            width: pageSize.width * canvasView.zoomScale,
            height: pageSize.height * canvasView.zoomScale
        )
        syncPaperViewLayout()
        updateContentInsets()
    }

    private func syncPaperViewLayout() {
        let scale = canvasView.zoomScale
        let targetFrame = CGRect(
            x: 0,
            y: 0,
            width: pageSize.width * scale,
            height: pageSize.height * scale
        )
        if paperView.frame != targetFrame {
            paperView.frame = targetFrame
            paperView.setNeedsDisplay()
        }
        canvasView.sendSubviewToBack(paperView)
    }

    private func applySharpnessScale() {
        let screenScale = window?.screen.scale ?? UIScreen.main.scale
        let effectiveScale = min(screenScale * max(1.0, canvasView.zoomScale), screenScale * 3.0)

        canvasView.contentScaleFactor = screenScale
        canvasView.layer.contentsScale = screenScale
        canvasView.layer.shouldRasterize = false

        paperView.contentScaleFactor = screenScale
        paperView.layer.contentsScale = screenScale
        paperView.layer.shouldRasterize = false

        for subview in canvasView.subviews where subview !== paperView {
            subview.contentScaleFactor = effectiveScale
            subview.layer.contentsScale = effectiveScale
            subview.layer.shouldRasterize = false
        }
    }

    private func updateContentInsets() {
        let scaledWidth = pageSize.width * canvasView.zoomScale
        let scaledHeight = pageSize.height * canvasView.zoomScale

        let horizontalInset = max((bounds.width - scaledWidth) * 0.5, 16)
        let topInset = max((bounds.height - scaledHeight) * 0.5, 20)
        let bottomInset = max(topInset, 36)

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

    // MARK: - PKCanvasViewDelegate / UIScrollViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        requestFocus()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoadingDrawing else { return }
        persistCurrentDrawing()
        onUndoStateChanged?()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        syncPaperViewLayout()
        updateContentInsets()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        syncPaperViewLayout()
        applySharpnessScale()
        paperView.setNeedsDisplay()
        updateContentInsets()
    }
}

struct NotebookCanvasView: UIViewRepresentable {
    let pageID: UUID
    let paperColor: PaperColor
    let paperTemplate: PaperTemplate
    let orientation: PageOrientation
    let pencilOnlyMode: Bool
    let paneSlot: EditorPaneSlot
    let toolPickerManager: WorkspaceToolPickerManager
    let controller: NotebookCanvasController
    let loadDrawing: (UUID) -> PKDrawing
    let saveDrawing: (UUID, PKDrawing) -> Void

    func makeUIView(context: Context) -> NiraNotebookContainerView {
        let container = NiraNotebookContainerView()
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
        container.loadPage(pageID: pageID, drawing: loadDrawing(pageID))
        return container
    }

    func updateUIView(_ uiView: NiraNotebookContainerView, context: Context) {
        controller.containerView = uiView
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

        if uiView.currentPageID != pageID {
            uiView.loadPage(pageID: pageID, drawing: loadDrawing(pageID))
        }
    }

    static func dismantleUIView(_ uiView: NiraNotebookContainerView, coordinator: ()) {
        uiView.persistCurrentDrawing()
        uiView.toolPickerManager?.unregisterCanvas(uiView.canvasView)
    }
}
