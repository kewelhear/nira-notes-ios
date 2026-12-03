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
        containerView?.canvasView.undoManager?.undo()
        refreshUndoState()
    }

    func redo() {
        containerView?.canvasView.undoManager?.redo()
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

    func saveNow() {
        containerView?.persistCurrentDrawing()
    }

    func refreshUndoState() {
        guard let undoManager = containerView?.canvasView.undoManager else {
            canUndo = false
            canRedo = false
            return
        }
        canUndo = undoManager.canUndo
        canRedo = undoManager.canRedo
    }
}

final class NiraNotebookContainerView: UIView, PKCanvasViewDelegate {
    let canvasView = PKCanvasView()
    let paperView = PaperTemplateUIView()
    let toolPicker = PKToolPicker()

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
                canvasView.overrideUserInterfaceStyle = paperColor.isDark ? .dark : .light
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

    var isToolPickerVisible: Bool = true {
        didSet {
            if oldValue != isToolPickerVisible {
                updateToolPickerVisibility()
            }
        }
    }

    var onDrawingChanged: ((UUID, PKDrawing) -> Void)?
    var onUndoStateChanged: (() -> Void)?

    private(set) var currentPageID: UUID?
    private var isLoadingDrawing = false
    private var hasAppliedInitialFit = false
    private var lastBoundsSize: CGSize = .zero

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
        canvasView.alwaysBounceVertical = true
        canvasView.alwaysBounceHorizontal = true
        canvasView.minimumZoomScale = 0.5
        canvasView.maximumZoomScale = 4.0
        canvasView.bouncesZoom = true
        canvasView.showsVerticalScrollIndicator = true
        canvasView.showsHorizontalScrollIndicator = true
        canvasView.delegate = self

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

        toolPicker.addObserver(canvasView)
        configureCanvasSize()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            DispatchQueue.main.async { [weak self] in
                self?.updateToolPickerVisibility()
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

    func loadPage(pageID: UUID, drawing: PKDrawing) {
        if currentPageID == pageID { return }

        // Persist outgoing page before switching
        persistCurrentDrawing()

        currentPageID = pageID
        isLoadingDrawing = true
        canvasView.drawing = drawing
        canvasView.undoManager?.removeAllActions()
        isLoadingDrawing = false

        syncPaperViewLayout()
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
        let horizontalPadding: CGFloat = 48
        let verticalPadding: CGFloat = 48
        let availableWidth = max(bounds.width - horizontalPadding, 100)
        let availableHeight = max(bounds.height - verticalPadding, 100)

        let widthScale = availableWidth / pageSize.width
        let heightScale = availableHeight / pageSize.height
        let targetScale = min(max(min(widthScale, heightScale), canvasView.minimumZoomScale), 1.35)

        canvasView.setZoomScale(targetScale, animated: animated)
        syncPaperViewLayout()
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

    private func updateContentInsets() {
        let scaledWidth = pageSize.width * canvasView.zoomScale
        let scaledHeight = pageSize.height * canvasView.zoomScale

        let horizontalInset = max((bounds.width - scaledWidth) * 0.5, 24)
        let topInset = max((bounds.height - scaledHeight) * 0.5, 24)
        let bottomInset = max(topInset, 120) // Extra space for floating PKToolPicker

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

    private func updateToolPickerVisibility() {
        guard window != nil else { return }
        toolPicker.setVisible(isToolPickerVisible, forFirstResponder: canvasView)
        if isToolPickerVisible {
            if !canvasView.isFirstResponder {
                canvasView.becomeFirstResponder()
            }
        } else {
            if canvasView.isFirstResponder {
                canvasView.resignFirstResponder()
            }
        }
    }

    // MARK: - PKCanvasViewDelegate / UIScrollViewDelegate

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
    let isToolPickerVisible: Bool
    let controller: NotebookCanvasController
    let loadDrawing: (UUID) -> PKDrawing
    let saveDrawing: (UUID, PKDrawing) -> Void

    func makeUIView(context: Context) -> NiraNotebookContainerView {
        let container = NiraNotebookContainerView()
        container.pageSize = orientation.pageSize
        container.paperColor = paperColor
        container.paperTemplate = paperTemplate
        container.isToolPickerVisible = isToolPickerVisible
        container.setPencilOnly(pencilOnlyMode)

        container.onDrawingChanged = { pageID, drawing in
            saveDrawing(pageID, drawing)
        }
        container.onUndoStateChanged = { [weak controller] in
            controller?.refreshUndoState()
        }

        controller.containerView = container
        container.loadPage(pageID: pageID, drawing: loadDrawing(pageID))
        return container
    }

    func updateUIView(_ uiView: NiraNotebookContainerView, context: Context) {
        controller.containerView = uiView
        uiView.pageSize = orientation.pageSize
        uiView.paperColor = paperColor
        uiView.paperTemplate = paperTemplate
        uiView.setPencilOnly(pencilOnlyMode)
        uiView.isToolPickerVisible = isToolPickerVisible

        uiView.onDrawingChanged = { pageID, drawing in
            saveDrawing(pageID, drawing)
        }
        uiView.onUndoStateChanged = { [weak controller] in
            controller?.refreshUndoState()
        }

        if uiView.currentPageID != pageID {
            uiView.loadPage(pageID: pageID, drawing: loadDrawing(pageID))
        }
    }

    static func dismantleUIView(_ uiView: NiraNotebookContainerView, coordinator: ()) {
        uiView.persistCurrentDrawing()
        uiView.toolPicker.setVisible(false, forFirstResponder: uiView.canvasView)
        uiView.toolPicker.removeObserver(uiView.canvasView)
    }
}
