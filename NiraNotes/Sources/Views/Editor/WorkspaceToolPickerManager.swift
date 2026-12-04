import Observation
import PencilKit
import SwiftUI
import UIKit

enum EditorPaneSlot: String, Hashable, Identifiable, Sendable {
    case primary
    case secondary

    var id: String { rawValue }
}

enum DrawingToolKind: String, CaseIterable, Identifiable, Sendable {
    case ballpoint
    case fountain
    case fineliner
    case pencil
    case crayon
    case watercolor
    case dashedPen
    case dottedPen
    case highlighter
    case laserPointer
    case eraser
    case lasso

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ballpoint: return "Tükenmez Kalem"
        case .fountain: return "Dolma Kalem"
        case .fineliner: return "Teknik Kalem"
        case .pencil: return "Kurşun Kalem"
        case .crayon: return "Pastel Boya"
        case .watercolor: return "Fırça / Suluboya"
        case .dashedPen: return "Kesikli Çizgi"
        case .dottedPen: return "Noktalı Çizgi"
        case .highlighter: return "Fosforlu Kalem"
        case .laserPointer: return "Lazer İşaretçi"
        case .eraser: return "Silgi"
        case .lasso: return "Kement"
        }
    }

    var systemImage: String {
        switch self {
        case .ballpoint: return "pencil.line"
        case .fountain: return "pencil.tip"
        case .fineliner: return "scribble"
        case .pencil: return "pencil"
        case .crayon: return "scribble.variable"
        case .watercolor: return "paintbrush.pointed.fill"
        case .dashedPen: return "line.horizontal.3"
        case .dottedPen: return "ellipsis"
        case .highlighter: return "highlighter"
        case .laserPointer: return "wand.and.rays"
        case .eraser: return "eraser.fill"
        case .lasso: return "lasso"
        }
    }

    var isInkingTool: Bool {
        switch self {
        case .ballpoint, .fountain, .fineliner, .pencil, .crayon, .watercolor,
             .dashedPen, .dottedPen, .highlighter, .laserPointer:
            return true
        case .eraser, .lasso:
            return false
        }
    }

    var supportsDrawAndHold: Bool {
        switch self {
        case .ballpoint, .fountain, .fineliner, .pencil, .crayon, .watercolor,
             .dashedPen, .dottedPen, .highlighter:
            return true
        case .laserPointer, .eraser, .lasso:
            return false
        }
    }

    var inkType: PKInkingTool.InkType? {
        switch self {
        case .ballpoint: return .monoline
        case .fountain: return .fountainPen
        case .fineliner: return .pen
        case .pencil: return .pencil
        case .crayon: return .crayon
        case .watercolor: return .watercolor
        case .dashedPen: return .monoline
        case .dottedPen: return .monoline
        case .highlighter: return .marker
        case .laserPointer: return .monoline
        case .eraser, .lasso: return nil
        }
    }

    var widthRange: ClosedRange<CGFloat> {
        switch self {
        case .ballpoint: return 1.0...12.0
        case .fountain: return 1.5...16.0
        case .fineliner: return 0.6...6.0
        case .pencil: return 1.5...16.0
        case .crayon: return 4.0...28.0
        case .watercolor: return 6.0...36.0
        case .dashedPen: return 1.5...10.0
        case .dottedPen: return 2.0...12.0
        case .highlighter: return 8.0...36.0
        case .laserPointer: return 3.0...12.0
        case .eraser: return 6.0...48.0
        case .lasso: return 1.0...1.0
        }
    }

    var widthPresets: [CGFloat] {
        switch self {
        case .ballpoint: return [1.5, 2.5, 4.0, 6.5]
        case .fountain: return [2.0, 3.8, 6.0, 9.0]
        case .fineliner: return [0.8, 1.3, 2.0, 3.2]
        case .pencil: return [2.0, 3.5, 6.0, 10.0]
        case .crayon: return [6.0, 10.0, 16.0, 24.0]
        case .watercolor: return [8.0, 14.0, 22.0, 32.0]
        case .dashedPen: return [2.0, 3.5, 5.5, 8.0]
        case .dottedPen: return [2.5, 4.0, 6.5, 9.5]
        case .highlighter: return [12.0, 18.0, 24.0, 32.0]
        case .laserPointer: return [4.0, 6.0, 8.5, 11.0]
        case .eraser: return [8.0, 16.0, 28.0, 42.0]
        case .lasso: return []
        }
    }

    var defaultWidth: CGFloat {
        switch self {
        case .ballpoint: return 2.5
        case .fountain: return 3.8
        case .fineliner: return 1.3
        case .pencil: return 3.5
        case .crayon: return 10.0
        case .watercolor: return 14.0
        case .dashedPen: return 3.2
        case .dottedPen: return 4.0
        case .highlighter: return 18.0
        case .laserPointer: return 6.0
        case .eraser: return 16.0
        case .lasso: return 1.0
        }
    }
}

enum EraserMode: String, CaseIterable, Identifiable, Sendable {
    case vector
    case bitmap

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .vector: return "Nesne Silgisi"
        case .bitmap: return "Piksel Silgisi"
        }
    }

    var subtitle: String {
        switch self {
        case .vector: return "Dokunulan çizginin tamamını siler"
        case .bitmap: return "Yalnızca temas edilen alanı siler"
        }
    }

    var pkEraserType: PKEraserTool.EraserType {
        switch self {
        case .vector: return .vector
        case .bitmap: return .bitmap
        }
    }
}

struct PenColorPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let uiColor: UIColor

    var swiftUIColor: Color {
        Color(uiColor: uiColor)
    }

    static let standardPenPalette: [PenColorPreset] = [
        PenColorPreset(id: "black", name: "Siyah", uiColor: UIColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1.0)),
        PenColorPreset(id: "navy", name: "Koyu Lacivert", uiColor: UIColor(red: 0.11, green: 0.22, blue: 0.49, alpha: 1.0)),
        PenColorPreset(id: "red", name: "Kırmızı", uiColor: UIColor(red: 0.84, green: 0.16, blue: 0.18, alpha: 1.0)),
        PenColorPreset(id: "green", name: "Yeşil", uiColor: UIColor(red: 0.11, green: 0.52, blue: 0.30, alpha: 1.0)),
        PenColorPreset(id: "orange", name: "Turuncu", uiColor: UIColor(red: 0.90, green: 0.42, blue: 0.08, alpha: 1.0)),
        PenColorPreset(id: "purple", name: "Mor", uiColor: UIColor(red: 0.45, green: 0.20, blue: 0.82, alpha: 1.0))
    ]

    static let highlighterPalette: [PenColorPreset] = [
        PenColorPreset(id: "hl_yellow", name: "Sarı", uiColor: UIColor(red: 1.00, green: 0.88, blue: 0.18, alpha: 1.0)),
        PenColorPreset(id: "hl_pink", name: "Pembe", uiColor: UIColor(red: 1.00, green: 0.44, blue: 0.65, alpha: 1.0)),
        PenColorPreset(id: "hl_green", name: "Yeşil", uiColor: UIColor(red: 0.34, green: 0.88, blue: 0.48, alpha: 1.0)),
        PenColorPreset(id: "hl_blue", name: "Mavi", uiColor: UIColor(red: 0.30, green: 0.68, blue: 1.00, alpha: 1.0)),
        PenColorPreset(id: "hl_orange", name: "Turuncu", uiColor: UIColor(red: 1.00, green: 0.62, blue: 0.24, alpha: 1.0))
    ]
}

private final class WeakCanvasBox {
    weak var canvas: PKCanvasView?
    var widthScale: CGFloat

    init(_ canvas: PKCanvasView, widthScale: CGFloat = 1.0) {
        self.canvas = canvas
        self.widthScale = widthScale
    }
}

/// Manages Nira Notes' embedded icon-first custom drawing toolbar state across single-pane and Split View editors
/// without using Apple's floating `PKToolPicker`.
@MainActor
@Observable
final class WorkspaceToolPickerManager {
    var activePane: EditorPaneSlot = .primary

    /// Controls visibility of the embedded Custom Drawing Bar.
    var isToolPickerVisible: Bool = true

    var selectedTool: DrawingToolKind = .ballpoint {
        didSet {
            if oldValue != selectedTool {
                previousTool = oldValue
            }
            if selectedTool != .eraser {
                previousNonEraserTool = selectedTool
            }
            applyCurrentToolToAllCanvases()
        }
    }

    var previousTool: DrawingToolKind = .fountain
    var previousNonEraserTool: DrawingToolKind = .ballpoint

    /// Straight-line lock option for the Highlighter tool.
    var highlighterStraightLineLock: Bool = false

    /// Synced from AppSettingsStore
    var pencilDoubleTapAction: PencilDoubleTapAction = .switchToEraser
    var drawAndHoldEnabled: Bool = true

    var eraserMode: EraserMode = .vector {
        didSet {
            applyCurrentToolToAllCanvases()
        }
    }

    var eraserWidth: CGFloat = DrawingToolKind.eraser.defaultWidth {
        didSet {
            applyCurrentToolToAllCanvases()
        }
    }

    private var toolWidths: [DrawingToolKind: CGFloat] = [
        .ballpoint: DrawingToolKind.ballpoint.defaultWidth,
        .fountain: DrawingToolKind.fountain.defaultWidth,
        .fineliner: DrawingToolKind.fineliner.defaultWidth,
        .pencil: DrawingToolKind.pencil.defaultWidth,
        .crayon: DrawingToolKind.crayon.defaultWidth,
        .watercolor: DrawingToolKind.watercolor.defaultWidth,
        .dashedPen: DrawingToolKind.dashedPen.defaultWidth,
        .dottedPen: DrawingToolKind.dottedPen.defaultWidth,
        .highlighter: DrawingToolKind.highlighter.defaultWidth,
        .laserPointer: DrawingToolKind.laserPointer.defaultWidth
    ]

    private var toolColors: [DrawingToolKind: UIColor] = [
        .ballpoint: PenColorPreset.standardPenPalette[0].uiColor,
        .fountain: PenColorPreset.standardPenPalette[1].uiColor,
        .fineliner: PenColorPreset.standardPenPalette[0].uiColor,
        .pencil: UIColor(red: 0.22, green: 0.23, blue: 0.26, alpha: 1.0),
        .crayon: PenColorPreset.standardPenPalette[4].uiColor,
        .watercolor: PenColorPreset.standardPenPalette[5].uiColor,
        .dashedPen: PenColorPreset.standardPenPalette[1].uiColor,
        .dottedPen: PenColorPreset.standardPenPalette[3].uiColor,
        .highlighter: PenColorPreset.highlighterPalette[0].uiColor,
        .laserPointer: UIColor(red: 0.96, green: 0.16, blue: 0.20, alpha: 1.0)
    ]

    // Active pane undo/redo reflection for the embedded drawing bar
    var canUndoActivePane: Bool = false
    var canRedoActivePane: Bool = false

    @ObservationIgnored private var registeredCanvases: [ObjectIdentifier: WeakCanvasBox] = [:]
    @ObservationIgnored private weak var focusedCanvas: PKCanvasView?
    @ObservationIgnored private var paneUndoHandlers: [EditorPaneSlot: () -> Void] = [:]
    @ObservationIgnored private var paneRedoHandlers: [EditorPaneSlot: () -> Void] = [:]
    @ObservationIgnored private var paneInsertImageHandlers: [EditorPaneSlot: ([UIImage]) -> Void] = [:]
    @ObservationIgnored var onRequestInsertMedia: ((MediaInsertSource) -> Void)?

    var currentWidth: CGFloat {
        if selectedTool == .eraser {
            return eraserWidth
        }
        return toolWidths[selectedTool] ?? selectedTool.defaultWidth
    }

    func setCurrentWidth(_ newWidth: CGFloat) {
        let range = selectedTool.widthRange
        let clamped = min(max(newWidth, range.lowerBound), range.upperBound)
        if selectedTool == .eraser {
            if abs(eraserWidth - clamped) > 0.01 {
                eraserWidth = clamped
            }
        } else if selectedTool.isInkingTool {
            if abs((toolWidths[selectedTool] ?? selectedTool.defaultWidth) - clamped) > 0.01 {
                toolWidths[selectedTool] = clamped
                applyCurrentToolToAllCanvases()
            }
        }
    }

    var currentUIColor: UIColor {
        toolColors[selectedTool] ?? PenColorPreset.standardPenPalette[0].uiColor
    }

    var currentSwiftUIColor: Color {
        Color(uiColor: currentUIColor)
    }

    func setCurrentColor(_ uiColor: UIColor) {
        guard selectedTool.isInkingTool else { return }
        toolColors[selectedTool] = uiColor
        applyCurrentToolToAllCanvases()
    }

    func setCurrentColor(_ swiftUIColor: Color) {
        setCurrentColor(UIColor(swiftUIColor))
    }

    func color(for tool: DrawingToolKind) -> Color {
        Color(uiColor: toolColors[tool] ?? PenColorPreset.standardPenPalette[0].uiColor)
    }

    func uiColor(for tool: DrawingToolKind) -> UIColor {
        toolColors[tool] ?? PenColorPreset.standardPenPalette[0].uiColor
    }

    var currentPKTool: PKTool {
        pkTool(forWidthScale: 1.0)
    }

    func pkTool(forWidthScale widthScale: CGFloat) -> PKTool {
        let safeScale = min(max(widthScale, 0.20), 2.5)

        switch selectedTool {
        case .ballpoint, .fountain, .fineliner, .pencil, .crayon, .dashedPen, .dottedPen:
            let inkType = selectedTool.inkType ?? .monoline
            let rawWidth = (toolWidths[selectedTool] ?? selectedTool.defaultWidth) * safeScale
            let clamped = min(max(rawWidth, 0.35), inkType.validWidthRange.upperBound)
            let opaqueColor = (toolColors[selectedTool] ?? .black).withAlphaComponent(1.0)
            return PKInkingTool(inkType, color: opaqueColor, width: clamped)

        case .watercolor:
            let inkType = PKInkingTool.InkType.watercolor
            let rawWidth = (toolWidths[.watercolor] ?? DrawingToolKind.watercolor.defaultWidth) * safeScale
            let clamped = min(max(rawWidth, 2.0), inkType.validWidthRange.upperBound)
            let baseColor = toolColors[.watercolor] ?? PenColorPreset.standardPenPalette[5].uiColor
            return PKInkingTool(inkType, color: baseColor.withAlphaComponent(0.75), width: clamped)

        case .highlighter:
            let inkType = PKInkingTool.InkType.marker
            let rawWidth = (toolWidths[.highlighter] ?? DrawingToolKind.highlighter.defaultWidth) * safeScale
            let clamped = min(max(rawWidth, 2.0), inkType.validWidthRange.upperBound)
            let baseColor = toolColors[.highlighter] ?? PenColorPreset.highlighterPalette[0].uiColor
            let translucentColor = baseColor.withAlphaComponent(0.38)
            return PKInkingTool(inkType, color: translucentColor, width: clamped)

        case .laserPointer:
            let inkType = PKInkingTool.InkType.monoline
            let rawWidth = (toolWidths[.laserPointer] ?? DrawingToolKind.laserPointer.defaultWidth) * safeScale
            let clamped = min(max(rawWidth, 2.0), inkType.validWidthRange.upperBound)
            let baseColor = toolColors[.laserPointer] ?? UIColor(red: 0.96, green: 0.16, blue: 0.20, alpha: 1.0)
            return PKInkingTool(inkType, color: baseColor.withAlphaComponent(0.92), width: clamped)

        case .eraser:
            let scaledEraserWidth = min(max(eraserWidth * safeScale, 2.0), 64.0)
            return PKEraserTool(eraserMode.pkEraserType, width: scaledEraserWidth)

        case .lasso:
            return PKLassoTool()
        }
    }

    // MARK: - Apple Pencil Double Tap

    func handlePencilDoubleTap() {
        switch pencilDoubleTapAction {
        case .disabled:
            return
        case .switchToEraser:
            if selectedTool == .eraser {
                selectedTool = previousNonEraserTool
            } else {
                previousNonEraserTool = selectedTool
                selectedTool = .eraser
            }
        case .switchToLastTool:
            let target = previousTool
            selectedTool = target
        }
    }

    // MARK: - Canvas Registration & Focus

    func registerCanvas(_ canvas: PKCanvasView, widthScale: CGFloat = 1.0) {
        cleanupDeadCanvases()
        let key = ObjectIdentifier(canvas)
        if let existing = registeredCanvases[key] {
            if abs(existing.widthScale - widthScale) > 0.02 {
                existing.widthScale = widthScale
                canvas.tool = pkTool(forWidthScale: widthScale)
            }
            return
        }
        registeredCanvases[key] = WeakCanvasBox(canvas, widthScale: widthScale)
        canvas.tool = pkTool(forWidthScale: widthScale)
    }

    func updateWidthScale(_ widthScale: CGFloat, for canvas: PKCanvasView) {
        let key = ObjectIdentifier(canvas)
        if let existing = registeredCanvases[key] {
            if abs(existing.widthScale - widthScale) > 0.02 {
                existing.widthScale = widthScale
                canvas.tool = pkTool(forWidthScale: widthScale)
            }
        } else {
            registerCanvas(canvas, widthScale: widthScale)
        }
    }

    func unregisterCanvas(_ canvas: PKCanvasView) {
        registeredCanvases.removeValue(forKey: ObjectIdentifier(canvas))
        if focusedCanvas === canvas {
            focusedCanvas = nil
            refreshActiveUndoState()
        }
    }

    func focus(canvas: PKCanvasView, in pane: EditorPaneSlot) {
        let key = ObjectIdentifier(canvas)
        if registeredCanvases[key] == nil {
            registerCanvas(canvas, widthScale: 1.0)
        }

        if focusedCanvas === canvas && activePane == pane {
            return
        }

        focusedCanvas = canvas
        let needsPaneUpdate = (activePane != pane)
        let newUndo = canvas.undoManager?.canUndo ?? false
        let newRedo = canvas.undoManager?.canRedo ?? false

        if needsPaneUpdate || canUndoActivePane != newUndo || canRedoActivePane != newRedo {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.activePane != pane {
                    self.activePane = pane
                }
                if self.canUndoActivePane != newUndo {
                    self.canUndoActivePane = newUndo
                }
                if self.canRedoActivePane != newRedo {
                    self.canRedoActivePane = newRedo
                }
            }
        }
    }

    func registerUndoRedoHandlers(
        for pane: EditorPaneSlot,
        undo: @escaping () -> Void,
        redo: @escaping () -> Void
    ) {
        paneUndoHandlers[pane] = undo
        paneRedoHandlers[pane] = redo
    }

    func registerInsertImagesHandler(
        for pane: EditorPaneSlot,
        handler: @escaping ([UIImage]) -> Void
    ) {
        paneInsertImageHandlers[pane] = handler
    }

    func requestInsertMedia(_ source: MediaInsertSource) {
        onRequestInsertMedia?(source)
    }

    func insertImagesIntoActivePane(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        if let handler = paneInsertImageHandlers[activePane] ?? paneInsertImageHandlers[.primary] {
            handler(images)
        }
    }

    func updateUndoState(for pane: EditorPaneSlot, canUndo: Bool, canRedo: Bool) {
        guard activePane == pane else { return }
        guard canUndoActivePane != canUndo || canRedoActivePane != canRedo else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.activePane == pane else { return }
            if self.canUndoActivePane != canUndo {
                self.canUndoActivePane = canUndo
            }
            if self.canRedoActivePane != canRedo {
                self.canRedoActivePane = canRedo
            }
        }
    }

    func undoActivePane() {
        if let handler = paneUndoHandlers[activePane] {
            handler()
        } else {
            focusedCanvas?.undoManager?.undo()
            refreshActiveUndoState()
        }
    }

    func redoActivePane() {
        if let handler = paneRedoHandlers[activePane] {
            handler()
        } else {
            focusedCanvas?.undoManager?.redo()
            refreshActiveUndoState()
        }
    }

    func hideAll() {
        focusedCanvas = nil
    }

    private func applyCurrentToolToAllCanvases() {
        cleanupDeadCanvases()
        for box in registeredCanvases.values {
            guard let canvas = box.canvas else { continue }
            canvas.tool = pkTool(forWidthScale: box.widthScale)
        }
    }

    private func refreshActiveUndoState() {
        let newUndo = focusedCanvas?.undoManager?.canUndo ?? false
        let newRedo = focusedCanvas?.undoManager?.canRedo ?? false
        guard canUndoActivePane != newUndo || canRedoActivePane != newRedo else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.canUndoActivePane != newUndo {
                self.canUndoActivePane = newUndo
            }
            if self.canRedoActivePane != newRedo {
                self.canRedoActivePane = newRedo
            }
        }
    }

    private func cleanupDeadCanvases() {
        registeredCanvases = registeredCanvases.filter { $0.value.canvas != nil }
    }
}

/// Passive touch observer that detects when a user interacts with a pane (finger or Apple Pencil)
/// without interfering with PencilKit drawing, scrolling, or pinch-to-zoom gestures.
final class PassiveFocusGestureRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let onTouchBegan: () -> Void

    init(onTouchBegan: @escaping () -> Void) {
        self.onTouchBegan = onTouchBegan
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        requiresExclusiveTouchType = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        onTouchBegan()
        state = .failed
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

/// Bridges Apple Pencil body double-tap (`UIPencilInteraction`) to `WorkspaceToolPickerManager`.
@MainActor
final class PencilDoubleTapCoordinator: NSObject, @preconcurrency UIPencilInteractionDelegate {
    private let onDoubleTap: @MainActor () -> Void

    init(onDoubleTap: @escaping @MainActor () -> Void) {
        self.onDoubleTap = onDoubleTap
        super.init()
    }

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        onDoubleTap()
    }
}
