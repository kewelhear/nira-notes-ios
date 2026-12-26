import Observation
import PencilKit
import SwiftUI
import UIKit

@MainActor
@Observable
final class AgendaDrawingController {
    var canUndo: Bool = false
    var canRedo: Bool = false

    @ObservationIgnored fileprivate weak var hostView: AgendaCanvasHostView?

    func undo() {
        hostView?.performUndo()
    }

    func redo() {
        hostView?.performRedo()
    }

    func clear() {
        hostView?.clearDrawing()
    }

    func saveNow() {
        hostView?.persistCurrentDrawingNow(synchronous: false)
    }

    func refreshUndoState() {
        let um = hostView?.canvasView.undoManager
        let newUndo = um?.canUndo ?? false
        let newRedo = um?.canRedo ?? false
        guard canUndo != newUndo || canRedo != newRedo else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.canUndo != newUndo { self.canUndo = newUndo }
            if self.canRedo != newRedo { self.canRedo = newRedo }
        }
    }
}

/// Subtle warm-ivory dotted stationery backing so Apple Pencil handwriting & diagrams
/// remain crisp and natural in both iPadOS Light and Dark Mode.
private final class AgendaStationeryBackdropView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = PaperColor.cream.uiColor
        isOpaque = true
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = PaperColor.cream.uiColor
        isOpaque = true
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(),
              bounds.width > 1,
              bounds.height > 1 else {
            return
        }
        PaperTemplateRenderer.draw(
            in: ctx,
            rect: bounds,
            pageSize: bounds.size,
            color: .cream,
            template: .dotted,
            spacing: 26,
            lineOpacity: .subtle
        )
    }
}

/// UIKit container hosting a `.pencilOnly`-friendly `PKCanvasView` connected to `WorkspaceToolPickerManager`,
/// `DrawHoldShapeCoordinator`, `LaserPointerOverlayController`, and `UIPencilInteraction` double-tap.
final class AgendaCanvasHostView: UIView, PKCanvasViewDelegate {
    private let backdropView = AgendaStationeryBackdropView()
    let canvasView = PKCanvasView()
    private let shapeSnapCoordinator = DrawHoldShapeCoordinator()
    private let laserOverlayController = LaserPointerOverlayController()
    private var pencilDoubleTapCoordinator: PencilDoubleTapCoordinator?
    private let pencilInteraction = UIPencilInteraction()

    weak var toolPickerManager: WorkspaceToolPickerManager? {
        didSet {
            shapeSnapCoordinator.updateToolPickerManager(toolPickerManager)
        }
    }
    weak var agendaStore: AgendaStore?
    weak var controller: AgendaDrawingController?

    private(set) var loadedDrawingURL: URL?
    private(set) var isActivelyDrawing: Bool = false
    private var isLoadingDrawing: Bool = false
    private var isUpdatingFromCanvas: Bool = false
    private var hasUnsavedChanges: Bool = false
    private var pendingSaveWorkItem: DispatchWorkItem?
    private var loadTask: Task<Void, Never>?
    private var loadGeneration: Int = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    private func setupViews() {
        backgroundColor = PaperColor.cream.uiColor
        clipsToBounds = true

        backdropView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(backdropView)

        canvasView.translatesAutoresizingMaskIntoConstraints = false
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        // Force .light so dark/navy/black inks render identically in Dark Mode over ivory stationery
        canvasView.overrideUserInterfaceStyle = .light
        // Disable internal scroll/zoom so outer SwiftUI ScrollView scrolls smoothly with 1 finger
        canvasView.isScrollEnabled = false
        canvasView.bounces = false
        canvasView.bouncesZoom = false
        canvasView.minimumZoomScale = 1.0
        canvasView.maximumZoomScale = 1.0
        canvasView.zoomScale = 1.0
        canvasView.panGestureRecognizer.isEnabled = false
        canvasView.pinchGestureRecognizer?.isEnabled = false
        canvasView.drawingPolicy = .pencilOnly
        canvasView.delegate = self
        addSubview(canvasView)

        NSLayoutConstraint.activate([
            backdropView.topAnchor.constraint(equalTo: topAnchor),
            backdropView.leadingAnchor.constraint(equalTo: leadingAnchor),
            backdropView.trailingAnchor.constraint(equalTo: trailingAnchor),
            backdropView.bottomAnchor.constraint(equalTo: bottomAnchor),

            canvasView.topAnchor.constraint(equalTo: topAnchor),
            canvasView.leadingAnchor.constraint(equalTo: leadingAnchor),
            canvasView.trailingAnchor.constraint(equalTo: trailingAnchor),
            canvasView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        shapeSnapCoordinator.attach(to: canvasView, toolPickerManager: toolPickerManager)
        laserOverlayController.attach(to: canvasView)

        let doubleTapCoordinator = PencilDoubleTapCoordinator { [weak self] in
            self?.toolPickerManager?.handlePencilDoubleTap()
        }
        self.pencilDoubleTapCoordinator = doubleTapCoordinator
        pencilInteraction.delegate = doubleTapCoordinator
        addInteraction(pencilInteraction)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        if size.width > 1, size.height > 1 {
            if abs(canvasView.contentSize.width - size.width) > 0.5
                || abs(canvasView.contentSize.height - size.height) > 0.5 {
                canvasView.contentSize = size
            }
        }
    }

    func configure(
        drawingURL: URL,
        pencilOnly: Bool,
        toolPickerManager: WorkspaceToolPickerManager,
        agendaStore: AgendaStore,
        controller: AgendaDrawingController
    ) {
        self.toolPickerManager = toolPickerManager
        self.agendaStore = agendaStore
        self.controller = controller
        controller.hostView = self

        let targetPolicy: PKCanvasViewDrawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        if canvasView.drawingPolicy != targetPolicy {
            canvasView.drawingPolicy = targetPolicy
        }

        // Register with widthScale 1.0 so pen widths from ToolPreferencesStore map 1:1
        toolPickerManager.registerCanvas(canvasView, widthScale: 1.0)
        toolPickerManager.registerUndoRedoHandlers(
            for: .primary,
            undo: { [weak self] in self?.performUndo() },
            redo: { [weak self] in self?.performRedo() }
        )

        if loadedDrawingURL != drawingURL {
            loadDrawing(from: drawingURL)
        }
    }

    private func loadDrawing(from url: URL) {
        persistCurrentDrawingNow(synchronous: false)
        loadTask?.cancel()
        shapeSnapCoordinator.clearPendingSnap()

        loadedDrawingURL = url
        hasUnsavedChanges = false
        loadGeneration += 1
        let expectedGen = loadGeneration

        isLoadingDrawing = true
        canvasView.drawing = PKDrawing()
        canvasView.undoManager?.removeAllActions()
        isLoadingDrawing = false
        controller?.refreshUndoState()

        loadTask = Task { [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) {
                AgendaStore.readDrawing(at: url)
            }.value

            guard let self,
                  !Task.isCancelled,
                  self.loadGeneration == expectedGen,
                  self.loadedDrawingURL == url,
                  !self.hasUnsavedChanges else {
                return
            }

            self.isLoadingDrawing = true
            self.canvasView.drawing = loaded
            self.canvasView.undoManager?.removeAllActions()
            self.isLoadingDrawing = false
            self.controller?.refreshUndoState()
        }
    }

    func performUndo() {
        canvasView.undoManager?.undo()
        hasUnsavedChanges = true
        persistCurrentDrawingNow(synchronous: false)
        controller?.refreshUndoState()
    }

    func performRedo() {
        canvasView.undoManager?.redo()
        hasUnsavedChanges = true
        persistCurrentDrawingNow(synchronous: false)
        controller?.refreshUndoState()
    }

    func clearDrawing() {
        guard !canvasView.drawing.strokes.isEmpty else { return }
        canvasView.drawing = PKDrawing()
        hasUnsavedChanges = true
        persistCurrentDrawingNow(synchronous: false)
        controller?.refreshUndoState()
    }

    private func scheduleDebouncedSave() {
        pendingSaveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.persistCurrentDrawingNow(synchronous: false)
        }
        pendingSaveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }

    func persistCurrentDrawingNow(synchronous: Bool) {
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        guard hasUnsavedChanges, let url = loadedDrawingURL else { return }
        hasUnsavedChanges = false
        agendaStore?.saveDrawing(canvasView.drawing, to: url, synchronous: synchronous)
    }

    func teardown() {
        pencilInteraction.isEnabled = false
        persistCurrentDrawingNow(synchronous: false)
        loadTask?.cancel()
        loadTask = nil
        shapeSnapCoordinator.clearPendingSnap()
        toolPickerManager?.unregisterCanvas(canvasView)
    }

    // MARK: - PKCanvasViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        isActivelyDrawing = true
        // Dismiss software keyboard smoothly when user starts writing with Apple Pencil
        window?.endEditing(false)
        toolPickerManager?.focus(canvas: canvasView, in: .primary)
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        isActivelyDrawing = false
        controller?.refreshUndoState()
        toolPickerManager?.updateUndoState(
            for: .primary,
            canUndo: canvasView.undoManager?.canUndo ?? false,
            canRedo: canvasView.undoManager?.canRedo ?? false
        )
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
            controller?.refreshUndoState()
        }
        scheduleDebouncedSave()
    }
}

/// SwiftUI wrapper for the hybrid Agenda Apple Pencil canvas.
struct AgendaDrawingCanvasView: UIViewRepresentable {
    let drawingURL: URL
    let pencilOnlyMode: Bool
    let toolPickerManager: WorkspaceToolPickerManager
    let agendaStore: AgendaStore
    let controller: AgendaDrawingController

    func makeUIView(context: Context) -> AgendaCanvasHostView {
        let host = AgendaCanvasHostView()
        host.configure(
            drawingURL: drawingURL,
            pencilOnly: pencilOnlyMode,
            toolPickerManager: toolPickerManager,
            agendaStore: agendaStore,
            controller: controller
        )
        return host
    }

    func updateUIView(_ uiView: AgendaCanvasHostView, context: Context) {
        // Never disturb an active Apple Pencil stroke
        guard !uiView.isActivelyDrawing else { return }
        uiView.configure(
            drawingURL: drawingURL,
            pencilOnly: pencilOnlyMode,
            toolPickerManager: toolPickerManager,
            agendaStore: agendaStore,
            controller: controller
        )
    }

    static func dismantleUIView(_ uiView: AgendaCanvasHostView, coordinator: ()) {
        uiView.teardown()
    }
}
