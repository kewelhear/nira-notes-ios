import Observation
import PencilKit
import UIKit

enum EditorPaneSlot: String, Hashable, Identifiable, Sendable {
    case primary
    case secondary

    var id: String { rawValue }
}

/// Manages a single shared `PKToolPicker` across single-pane and side-by-side Split View editors,
/// automatically transferring focus to whichever `PKCanvasView` the user touches or draws on.
@MainActor
@Observable
final class WorkspaceToolPickerManager {
    let toolPicker = PKToolPicker()

    var activePane: EditorPaneSlot = .primary

    var isToolPickerVisible: Bool = true {
        didSet {
            if oldValue != isToolPickerVisible {
                applyVisibilityToFocusedCanvas()
            }
        }
    }

    private weak var focusedCanvas: PKCanvasView?

    func registerCanvas(_ canvas: PKCanvasView) {
        toolPicker.addObserver(canvas)
        canvas.tool = toolPicker.selectedTool
    }

    func unregisterCanvas(_ canvas: PKCanvasView) {
        if focusedCanvas === canvas {
            toolPicker.setVisible(false, forFirstResponder: canvas)
            if canvas.isFirstResponder {
                canvas.resignFirstResponder()
            }
            focusedCanvas = nil
        }
        toolPicker.removeObserver(canvas)
    }

    func focus(canvas: PKCanvasView, in pane: EditorPaneSlot) {
        activePane = pane
        toolPicker.addObserver(canvas)
        canvas.tool = toolPicker.selectedTool

        let previous = focusedCanvas
        focusedCanvas = canvas

        guard canvas.window != nil else { return }

        if let previous, previous !== canvas {
            toolPicker.setVisible(false, forFirstResponder: previous)
        }

        toolPicker.setVisible(isToolPickerVisible, forFirstResponder: canvas)
        if isToolPickerVisible {
            if !canvas.isFirstResponder {
                canvas.becomeFirstResponder()
            }
        } else {
            if canvas.isFirstResponder {
                canvas.resignFirstResponder()
            }
        }
    }

    func applyVisibilityToFocusedCanvas() {
        guard let canvas = focusedCanvas, canvas.window != nil else { return }
        toolPicker.setVisible(isToolPickerVisible, forFirstResponder: canvas)
        if isToolPickerVisible {
            if !canvas.isFirstResponder {
                canvas.becomeFirstResponder()
            }
        } else {
            if canvas.isFirstResponder {
                canvas.resignFirstResponder()
            }
        }
    }

    func hideAll() {
        if let canvas = focusedCanvas {
            toolPicker.setVisible(false, forFirstResponder: canvas)
            if canvas.isFirstResponder {
                canvas.resignFirstResponder()
            }
        }
        focusedCanvas = nil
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
        // Fail immediately so no other gesture recognizer is ever blocked or delayed
        state = .failed
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
