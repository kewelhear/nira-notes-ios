import PencilKit
import UIKit

/// Passive layer placed inside `PKCanvasView` directly above the paper/PDF background and below PencilKit ink.
/// Displays all persisted `PageImageAttachment` items in exact canonical page coordinates scaled by `zoomScale`.
final class PageImageCanvasLayerView: UIView {
    private var itemViews: [UUID: UIImageView] = [:]
    private var imageCache: [String: UIImage] = [:]
    private var attachments: [PageImageAttachment] = []
    private var currentZoomScale: CGFloat = 1.0
    private var imagesDirectoryURL: URL?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = false
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = false
    }

    func setAttachments(
        _ newAttachments: [PageImageAttachment],
        imagesDirectoryURL: URL?,
        zoomScale: CGFloat
    ) {
        self.attachments = newAttachments.sorted { $0.zIndex < $1.zIndex }
        self.imagesDirectoryURL = imagesDirectoryURL
        self.currentZoomScale = max(zoomScale, 0.01)

        let activeIDs = Set(attachments.map(\.id))
        for (id, view) in itemViews where !activeIDs.contains(id) {
            view.removeFromSuperview()
            itemViews.removeValue(forKey: id)
        }

        for attachment in attachments {
            let imageView: UIImageView
            if let existing = itemViews[attachment.id] {
                imageView = existing
            } else {
                let created = UIImageView()
                created.contentMode = .scaleToFill
                created.clipsToBounds = true
                created.layer.cornerRadius = 4
                created.isUserInteractionEnabled = false
                addSubview(created)
                itemViews[attachment.id] = created
                imageView = created
            }

            // Preserve z-order
            bringSubviewToFront(imageView)

            if let cached = imageCache[attachment.fileName] {
                if imageView.image !== cached {
                    imageView.image = cached
                }
            } else if let dir = imagesDirectoryURL {
                let fileURL = dir.appendingPathComponent(attachment.fileName)
                let fileName = attachment.fileName
                let targetID = attachment.id
                Task.detached(priority: .userInitiated) {
                    guard let loaded = UIImage(contentsOfFile: fileURL.path) else { return }
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        self.imageCache[fileName] = loaded
                        self.itemViews[targetID]?.image = loaded
                    }
                }
            }

            applyGeometry(attachment: attachment, to: imageView, zoomScale: currentZoomScale)
        }
    }

    func updateGeometry(for attachment: PageImageAttachment, zoomScale: CGFloat) {
        currentZoomScale = max(zoomScale, 0.01)
        if let idx = attachments.firstIndex(where: { $0.id == attachment.id }) {
            attachments[idx] = attachment
        }
        if let imageView = itemViews[attachment.id] {
            applyGeometry(attachment: attachment, to: imageView, zoomScale: currentZoomScale)
        }
    }

    func syncZoomScale(_ zoomScale: CGFloat) {
        let safeZoom = max(zoomScale, 0.01)
        guard abs(currentZoomScale - safeZoom) > 0.0005 else { return }
        currentZoomScale = safeZoom
        for attachment in attachments {
            if let imageView = itemViews[attachment.id] {
                applyGeometry(attachment: attachment, to: imageView, zoomScale: safeZoom)
            }
        }
    }

    func cacheImage(_ image: UIImage, for fileName: String) {
        imageCache[fileName] = image
    }

    private func applyGeometry(attachment: PageImageAttachment, to imageView: UIImageView, zoomScale: CGFloat) {
        imageView.transform = .identity
        imageView.bounds = CGRect(
            origin: .zero,
            size: CGSize(width: attachment.width * zoomScale, height: attachment.height * zoomScale)
        )
        imageView.center = CGPoint(
            x: attachment.centerX * zoomScale,
            y: attachment.centerY * zoomScale
        )
        if abs(attachment.rotationRadians) > 0.0001 {
            imageView.transform = CGAffineTransform(rotationAngle: attachment.rotationRadians)
        }
    }
}

/// Interactive selection frame, corner resize handles, rotate handle, and floating action pill
/// overlaid in screen space above `PKCanvasView` with passthrough hit-testing so drawing is never blocked.
final class PageImageSelectionHUDView: UIView, UIGestureRecognizerDelegate {
    private enum CornerHandle: Int, CaseIterable {
        case topLeft = 0
        case topRight = 1
        case bottomRight = 2
        case bottomLeft = 3
    }

    var onAttachmentTransformed: ((PageImageAttachment, Bool) -> Void)?
    var onRotate90: ((UUID) -> Void)?
    var onBringToFront: ((UUID) -> Void)?
    var onDelete: ((UUID) -> Void)?
    var onDone: (() -> Void)?

    private weak var canvasView: PKCanvasView?
    private var selectedAttachment: PageImageAttachment?
    private var pageCanvasSize: CGSize = PageOrientation.portrait.pageSize

    // Visual elements
    private let selectionBoxView = UIView()
    private let borderLayer = CAShapeLayer()
    private var cornerHandles: [CornerHandle: UIView] = [:]
    private let rotateStemLayer = CAShapeLayer()
    private let rotateHandleView = UIView()
    private let actionBarContainer = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let actionStack = UIStackView()

    // Drag tracking state
    private var dragStartAttachment: PageImageAttachment?
    private var dragStartCanvasPoint: CGPoint = .zero
    private var dragStartCornerDistance: CGFloat = 1.0
    private var dragStartAngle: CGFloat = 0
    private var pinchStartAttachment: PageImageAttachment?
    private var rotationStartAttachment: PageImageAttachment?

    private let handleSize: CGFloat = 24
    private let rotateHandleOffset: CGFloat = 34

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

        // Selection box (rotated in screen coordinates)
        selectionBoxView.backgroundColor = UIColor.clear
        selectionBoxView.isHidden = true
        borderLayer.fillColor = UIColor.clear.cgColor
        borderLayer.strokeColor = UIColor.systemBlue.cgColor
        borderLayer.lineWidth = 2.0
        borderLayer.lineDashPattern = [6, 4]
        selectionBoxView.layer.addSublayer(borderLayer)
        addSubview(selectionBoxView)

        // Finger-only pan, pinch, and rotate on the selected image body
        let bodyPan = UIPanGestureRecognizer(target: self, action: #selector(handleBodyPan(_:)))
        bodyPan.maximumNumberOfTouches = 1
        bodyPan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        bodyPan.delegate = self
        selectionBoxView.addGestureRecognizer(bodyPan)

        let bodyPinch = UIPinchGestureRecognizer(target: self, action: #selector(handleBodyPinch(_:)))
        bodyPinch.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        bodyPinch.delegate = self
        selectionBoxView.addGestureRecognizer(bodyPinch)

        let bodyRotate = UIRotationGestureRecognizer(target: self, action: #selector(handleBodyRotate(_:)))
        bodyRotate.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        bodyRotate.delegate = self
        selectionBoxView.addGestureRecognizer(bodyRotate)

        // Rotate stem line
        rotateStemLayer.strokeColor = UIColor.systemBlue.cgColor
        rotateStemLayer.lineWidth = 1.8
        rotateStemLayer.isHidden = true
        layer.addSublayer(rotateStemLayer)

        // 4 corner resize handles (placed in HUD coordinates for constant crisp size at any zoom)
        for corner in CornerHandle.allCases {
            let handle = UIView(frame: CGRect(x: 0, y: 0, width: handleSize, height: handleSize))
            handle.backgroundColor = .white
            handle.layer.cornerRadius = handleSize * 0.5
            handle.layer.borderColor = UIColor.systemBlue.cgColor
            handle.layer.borderWidth = 2.5
            handle.layer.shadowColor = UIColor.black.cgColor
            handle.layer.shadowOpacity = 0.22
            handle.layer.shadowRadius = 3
            handle.layer.shadowOffset = CGSize(width: 0, height: 1)
            handle.tag = corner.rawValue
            handle.isHidden = true

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleCornerResizePan(_:)))
            pan.maximumNumberOfTouches = 1
            handle.addGestureRecognizer(pan)

            addSubview(handle)
            cornerHandles[corner] = handle
        }

        // Rotate handle knob
        rotateHandleView.frame = CGRect(x: 0, y: 0, width: 28, height: 28)
        rotateHandleView.backgroundColor = UIColor.systemBlue
        rotateHandleView.layer.cornerRadius = 14
        rotateHandleView.layer.borderColor = UIColor.white.cgColor
        rotateHandleView.layer.borderWidth = 2.0
        rotateHandleView.layer.shadowColor = UIColor.black.cgColor
        rotateHandleView.layer.shadowOpacity = 0.25
        rotateHandleView.layer.shadowRadius = 4
        rotateHandleView.layer.shadowOffset = CGSize(width: 0, height: 1)
        rotateHandleView.isHidden = true

        let rotateIcon = UIImageView(image: UIImage(systemName: "arrow.clockwise"))
        rotateIcon.tintColor = .white
        rotateIcon.contentMode = .scaleAspectFit
        rotateIcon.frame = CGRect(x: 6, y: 6, width: 16, height: 16)
        rotateHandleView.addSubview(rotateIcon)

        let rotatePan = UIPanGestureRecognizer(target: self, action: #selector(handleRotateKnobPan(_:)))
        rotatePan.maximumNumberOfTouches = 1
        rotateHandleView.addGestureRecognizer(rotatePan)
        addSubview(rotateHandleView)

        // Floating action bar (Rotate 90°, Bring to Front, Delete, Done)
        actionBarContainer.layer.cornerRadius = 18
        actionBarContainer.clipsToBounds = true
        actionBarContainer.layer.borderColor = UIColor.separator.withAlphaComponent(0.35).cgColor
        actionBarContainer.layer.borderWidth = 0.5
        actionBarContainer.isHidden = true

        actionStack.axis = .horizontal
        actionStack.spacing = 4
        actionStack.alignment = .center
        actionStack.translatesAutoresizingMaskIntoConstraints = false
        actionBarContainer.contentView.addSubview(actionStack)
        NSLayoutConstraint.activate([
            actionStack.topAnchor.constraint(equalTo: actionBarContainer.contentView.topAnchor, constant: 4),
            actionStack.bottomAnchor.constraint(equalTo: actionBarContainer.contentView.bottomAnchor, constant: -4),
            actionStack.leadingAnchor.constraint(equalTo: actionBarContainer.contentView.leadingAnchor, constant: 8),
            actionStack.trailingAnchor.constraint(equalTo: actionBarContainer.contentView.trailingAnchor, constant: -8)
        ])

        actionStack.addArrangedSubview(makeActionButton(
            systemImage: "rotate.right",
            tint: .label,
            accessibilityLabel: "90° Döndür",
            action: #selector(didTapRotate90)
        ))
        actionStack.addArrangedSubview(makeActionButton(
            systemImage: "square.2.layers.3d.top.filled",
            tint: .label,
            accessibilityLabel: "Öne Getir",
            action: #selector(didTapBringToFront)
        ))
        actionStack.addArrangedSubview(makeActionButton(
            systemImage: "trash",
            tint: .systemRed,
            accessibilityLabel: "Görseli Sil",
            action: #selector(didTapDelete)
        ))
        actionStack.addArrangedSubview(makeActionButton(
            systemImage: "checkmark.circle.fill",
            tint: .systemBlue,
            accessibilityLabel: "Bitti",
            action: #selector(didTapDone)
        ))

        addSubview(actionBarContainer)
    }

    private func makeActionButton(
        systemImage: String,
        tint: UIColor,
        accessibilityLabel: String,
        action: Selector
    ) -> UIButton {
        let btn = UIButton(type: .system)
        let config = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        btn.setImage(UIImage(systemName: systemImage, withConfiguration: config), for: .normal)
        btn.tintColor = tint
        btn.accessibilityLabel = accessibilityLabel
        btn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 32),
            btn.heightAnchor.constraint(equalToConstant: 28)
        ])
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    /// Pass-through hit testing: only intercept touches directly on the active selection box, handles, or action bar.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard selectedAttachment != nil else { return nil }

        // Action bar always takes top hit priority
        if !actionBarContainer.isHidden {
            let barPt = convert(point, to: actionBarContainer)
            if actionBarContainer.bounds.insetBy(dx: -4, dy: -4).contains(barPt) {
                return actionBarContainer.hitTest(barPt, with: event)
            }
        }

        // Rotate handle
        if !rotateHandleView.isHidden {
            let rotPt = convert(point, to: rotateHandleView)
            if rotateHandleView.bounds.insetBy(dx: -12, dy: -12).contains(rotPt) {
                return rotateHandleView
            }
        }

        // Corner resize handles
        for handle in cornerHandles.values where !handle.isHidden {
            let hPt = convert(point, to: handle)
            if handle.bounds.insetBy(dx: -12, dy: -12).contains(hPt) {
                return handle
            }
        }

        // Allow Apple Pencil to draw right on top of the selected image without getting captured by the box
        if let touches = event?.allTouches, touches.contains(where: { $0.type == .pencil }) {
            return nil
        }

        // Selection box body (for finger drag / pinch / rotate)
        if !selectionBoxView.isHidden {
            let boxPt = convert(point, to: selectionBoxView)
            if selectionBoxView.bounds.contains(boxPt) {
                return selectionBoxView
            }
        }

        return nil
    }

    func update(
        selectedAttachment: PageImageAttachment?,
        canvasView: PKCanvasView?,
        pageCanvasSize: CGSize
    ) {
        self.selectedAttachment = selectedAttachment
        self.canvasView = canvasView
        self.pageCanvasSize = pageCanvasSize
        syncOverlayPositions()
    }

    func syncOverlayPositions() {
        guard let attachment = selectedAttachment,
              let canvasView else {
            selectionBoxView.isHidden = true
            rotateHandleView.isHidden = true
            rotateStemLayer.isHidden = true
            actionBarContainer.isHidden = true
            for handle in cornerHandles.values { handle.isHidden = true }
            return
        }

        let zoom = max(canvasView.zoomScale, 0.01)
        let centerInCanvas = CGPoint(x: attachment.centerX * zoom, y: attachment.centerY * zoom)
        let centerInHUD = canvasView.convert(centerInCanvas, to: self)
        let scaledW = attachment.width * zoom
        let scaledH = attachment.height * zoom
        let angle = attachment.rotationRadians

        selectionBoxView.isHidden = false
        selectionBoxView.transform = .identity
        selectionBoxView.bounds = CGRect(x: 0, y: 0, width: scaledW, height: scaledH)
        selectionBoxView.center = centerInHUD
        selectionBoxView.transform = CGAffineTransform(rotationAngle: angle)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        borderLayer.frame = selectionBoxView.bounds
        borderLayer.path = UIBezierPath(roundedRect: selectionBoxView.bounds, cornerRadius: 4).cgPath
        CATransaction.commit()

        let halfW = scaledW * 0.5
        let halfH = scaledH * 0.5
        let cosA = cos(angle)
        let sinA = sin(angle)

        func transformedPoint(dx: CGFloat, dy: CGFloat) -> CGPoint {
            CGPoint(
                x: centerInHUD.x + dx * cosA - dy * sinA,
                y: centerInHUD.y + dx * sinA + dy * cosA
            )
        }

        let cornerCoords: [CornerHandle: CGPoint] = [
            .topLeft: transformedPoint(dx: -halfW, dy: -halfH),
            .topRight: transformedPoint(dx: halfW, dy: -halfH),
            .bottomRight: transformedPoint(dx: halfW, dy: halfH),
            .bottomLeft: transformedPoint(dx: -halfW, dy: halfH)
        ]

        for (corner, pt) in cornerCoords {
            if let handle = cornerHandles[corner] {
                handle.isHidden = false
                handle.center = pt
            }
        }

        // Rotate handle perched above the top center edge
        let topMid = transformedPoint(dx: 0, dy: -halfH)
        let rotateCenter = transformedPoint(dx: 0, dy: -(halfH + rotateHandleOffset))
        rotateHandleView.isHidden = false
        rotateHandleView.center = rotateCenter

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let stem = UIBezierPath()
        stem.move(to: topMid)
        stem.addLine(to: rotateCenter)
        rotateStemLayer.path = stem.cgPath
        rotateStemLayer.isHidden = false
        CATransaction.commit()

        // Position floating action pill above (or below if near top edge) the bounding box
        let barSize = CGSize(width: 162, height: 36)
        let minY = min(
            cornerCoords[.topLeft]!.y,
            cornerCoords[.topRight]!.y,
            cornerCoords[.bottomLeft]!.y,
            cornerCoords[.bottomRight]!.y,
            rotateCenter.y
        )
        let maxY = max(
            cornerCoords[.topLeft]!.y,
            cornerCoords[.topRight]!.y,
            cornerCoords[.bottomLeft]!.y,
            cornerCoords[.bottomRight]!.y
        )

        var barY = minY - 30
        if barY < 28 {
            barY = min(maxY + 34, bounds.height - 28)
        }
        let barX = min(max(centerInHUD.x, barSize.width * 0.5 + 10), max(bounds.width - barSize.width * 0.5 - 10, barSize.width * 0.5 + 10))
        actionBarContainer.isHidden = false
        actionBarContainer.bounds = CGRect(origin: .zero, size: barSize)
        actionBarContainer.center = CGPoint(x: barX, y: barY)
    }

    // MARK: - Gestures

    @objc private func handleBodyPan(_ gesture: UIPanGestureRecognizer) {
        guard let canvasView, var current = selectedAttachment else { return }
        let zoom = max(canvasView.zoomScale, 0.01)

        switch gesture.state {
        case .began:
            dragStartAttachment = current
            let pt = gesture.location(in: canvasView)
            dragStartCanvasPoint = CGPoint(x: pt.x / zoom, y: pt.y / zoom)

        case .changed:
            guard let start = dragStartAttachment else { return }
            let pt = gesture.location(in: canvasView)
            let canvasPt = CGPoint(x: pt.x / zoom, y: pt.y / zoom)
            let dx = canvasPt.x - dragStartCanvasPoint.x
            let dy = canvasPt.y - dragStartCanvasPoint.y

            current.centerX = clampCenterX(start.centerX + dx, width: current.width)
            current.centerY = clampCenterY(start.centerY + dy, height: current.height)
            selectedAttachment = current
            syncOverlayPositions()
            onAttachmentTransformed?(current, false)

        case .ended, .cancelled:
            if let final = selectedAttachment {
                onAttachmentTransformed?(final, true)
            }
            dragStartAttachment = nil

        default:
            break
        }
    }

    @objc private func handleCornerResizePan(_ gesture: UIPanGestureRecognizer) {
        guard let canvasView, var current = selectedAttachment else { return }
        let zoom = max(canvasView.zoomScale, 0.01)
        let ptInCanvas = gesture.location(in: canvasView)
        let canvasPt = CGPoint(x: ptInCanvas.x / zoom, y: ptInCanvas.y / zoom)

        switch gesture.state {
        case .began:
            dragStartAttachment = current
            let dist = hypot(canvasPt.x - current.centerX, canvasPt.y - current.centerY)
            dragStartCornerDistance = max(dist, 12)

        case .changed:
            guard let start = dragStartAttachment else { return }
            let currentDist = hypot(canvasPt.x - start.centerX, canvasPt.y - start.centerY)
            let scale = currentDist / max(dragStartCornerDistance, 12)

            let minSide: CGFloat = 60
            let maxWidth = max(pageCanvasSize.width * 1.45, 900)
            let maxHeight = max(pageCanvasSize.height * 1.45, 900)

            var newW = start.width * scale
            var newH = start.height * scale
            let aspect = start.width / max(start.height, 1)

            if min(newW, newH) < minSide {
                if newW < newH {
                    newW = minSide
                    newH = newW / aspect
                } else {
                    newH = minSide
                    newW = newH * aspect
                }
            }
            if newW > maxWidth {
                newW = maxWidth
                newH = newW / aspect
            }
            if newH > maxHeight {
                newH = maxHeight
                newW = newH * aspect
            }

            current.width = newW
            current.height = newH
            selectedAttachment = current
            syncOverlayPositions()
            onAttachmentTransformed?(current, false)

        case .ended, .cancelled:
            if let final = selectedAttachment {
                onAttachmentTransformed?(final, true)
            }
            dragStartAttachment = nil

        default:
            break
        }
    }

    @objc private func handleRotateKnobPan(_ gesture: UIPanGestureRecognizer) {
        guard let canvasView, var current = selectedAttachment else { return }
        let zoom = max(canvasView.zoomScale, 0.01)
        let ptInCanvas = gesture.location(in: canvasView)
        let canvasPt = CGPoint(x: ptInCanvas.x / zoom, y: ptInCanvas.y / zoom)

        let angleFromCenter = atan2(canvasPt.y - current.centerY, canvasPt.x - current.centerX)

        switch gesture.state {
        case .began:
            dragStartAttachment = current
            dragStartAngle = angleFromCenter

        case .changed:
            guard let start = dragStartAttachment else { return }
            var newAngle = start.rotationRadians + (angleFromCenter - dragStartAngle)
            newAngle = snapCardinalAngleIfClose(newAngle)
            current.rotationRadians = newAngle
            selectedAttachment = current
            syncOverlayPositions()
            onAttachmentTransformed?(current, false)

        case .ended, .cancelled:
            if let final = selectedAttachment {
                onAttachmentTransformed?(final, true)
            }
            dragStartAttachment = nil

        default:
            break
        }
    }

    @objc private func handleBodyPinch(_ gesture: UIPinchGestureRecognizer) {
        guard var current = selectedAttachment else { return }
        switch gesture.state {
        case .began:
            pinchStartAttachment = current
        case .changed:
            guard let start = pinchStartAttachment else { return }
            let scale = min(max(gesture.scale, 0.25), 4.0)
            let aspect = start.width / max(start.height, 1)
            let newW = min(max(start.width * scale, 60), max(pageCanvasSize.width * 1.45, 900))
            let newH = newW / aspect
            current.width = newW
            current.height = newH
            selectedAttachment = current
            syncOverlayPositions()
            onAttachmentTransformed?(current, false)
        case .ended, .cancelled:
            if let final = selectedAttachment {
                onAttachmentTransformed?(final, true)
            }
            pinchStartAttachment = nil
        default:
            break
        }
    }

    @objc private func handleBodyRotate(_ gesture: UIRotationGestureRecognizer) {
        guard var current = selectedAttachment else { return }
        switch gesture.state {
        case .began:
            rotationStartAttachment = current
        case .changed:
            guard let start = rotationStartAttachment else { return }
            current.rotationRadians = snapCardinalAngleIfClose(start.rotationRadians + gesture.rotation)
            selectedAttachment = current
            syncOverlayPositions()
            onAttachmentTransformed?(current, false)
        case .ended, .cancelled:
            if let final = selectedAttachment {
                onAttachmentTransformed?(final, true)
            }
            rotationStartAttachment = nil
        default:
            break
        }
    }

    // MARK: - Action Bar Targets

    @objc private func didTapRotate90() {
        guard let id = selectedAttachment?.id else { return }
        onRotate90?(id)
    }

    @objc private func didTapBringToFront() {
        guard let id = selectedAttachment?.id else { return }
        onBringToFront?(id)
    }

    @objc private func didTapDelete() {
        guard let id = selectedAttachment?.id else { return }
        onDelete?(id)
    }

    @objc private func didTapDone() {
        onDone?()
    }

    // MARK: - Helpers

    private func clampCenterX(_ x: CGFloat, width: CGFloat) -> CGFloat {
        let margin = min(width * 0.25, 40)
        return min(max(x, margin), max(pageCanvasSize.width - margin, margin))
    }

    private func clampCenterY(_ y: CGFloat, height: CGFloat) -> CGFloat {
        let margin = min(height * 0.25, 40)
        return min(max(y, margin), max(pageCanvasSize.height - margin, margin))
    }

    private func snapCardinalAngleIfClose(_ angle: CGFloat) -> CGFloat {
        let snapThreshold: CGFloat = 3.5 * .pi / 180.0
        let step: CGFloat = .pi * 0.5
        let nearest = (angle / step).rounded() * step
        if abs(angle - nearest) <= snapThreshold {
            return nearest
        }
        return angle
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        let isPinchOrRotate = (gestureRecognizer is UIPinchGestureRecognizer || gestureRecognizer is UIRotationGestureRecognizer)
            && (otherGestureRecognizer is UIPinchGestureRecognizer || otherGestureRecognizer is UIRotationGestureRecognizer)
        return isPinchOrRotate
    }
}

/// Shared coordinator managing page image loading, placement, finger tap/long-press selection,
/// drag/resize/rotate/delete persistence, and zoom synchronization for both Notebook and PDF editors.
@MainActor
final class PageImageLayerController: NSObject, UIGestureRecognizerDelegate {
    let canvasLayerView = PageImageCanvasLayerView()
    let selectionHUDView = PageImageSelectionHUDView()

    private weak var hostView: UIView?
    private weak var canvasView: PKCanvasView?
    private weak var backgroundView: UIView?
    private weak var store: LibraryStore?

    private var documentID: UUID?
    private var metadataURL: URL?
    private var imagesDirectoryURL: URL?
    private var pageCanvasSize: CGSize = PageOrientation.portrait.pageSize

    private(set) var attachments: [PageImageAttachment] = []
    private(set) var selectedAttachmentID: UUID?
    private var loadGeneration: Int = 0
    private var loadTask: Task<Void, Never>?

    func attach(
        to hostView: UIView,
        canvasView: PKCanvasView,
        above backgroundView: UIView
    ) {
        self.hostView = hostView
        self.canvasView = canvasView
        self.backgroundView = backgroundView

        canvasView.insertSubview(canvasLayerView, aboveSubview: backgroundView)

        selectionHUDView.translatesAutoresizingMaskIntoConstraints = false
        hostView.addSubview(selectionHUDView)
        NSLayoutConstraint.activate([
            selectionHUDView.topAnchor.constraint(equalTo: hostView.topAnchor),
            selectionHUDView.leadingAnchor.constraint(equalTo: hostView.leadingAnchor),
            selectionHUDView.trailingAnchor.constraint(equalTo: hostView.trailingAnchor),
            selectionHUDView.bottomAnchor.constraint(equalTo: hostView.bottomAnchor)
        ])

        selectionHUDView.onAttachmentTransformed = { [weak self] updated, shouldPersist in
            self?.applyUpdatedAttachment(updated, persist: shouldPersist)
        }
        selectionHUDView.onRotate90 = { [weak self] id in
            self?.rotateAttachmentBy90(id: id)
        }
        selectionHUDView.onBringToFront = { [weak self] id in
            self?.bringAttachmentToFront(id: id)
        }
        selectionHUDView.onDelete = { [weak self] id in
            self?.deleteAttachment(id: id)
        }
        selectionHUDView.onDone = { [weak self] in
            self?.selectAttachment(nil)
        }

        // Finger-only tap gesture on canvasView to select/deselect placed images without blocking Apple Pencil
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleCanvasFingerTap(_:)))
        tapGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        tapGesture.cancelsTouchesInView = false
        tapGesture.delaysTouchesBegan = false
        tapGesture.delaysTouchesEnded = false
        tapGesture.delegate = self
        canvasView.addGestureRecognizer(tapGesture)

        // Finger-only long press on an image to select and show quick context actions
        let longPressGesture = UILongPressGestureRecognizer(target: self, action: #selector(handleCanvasLongPress(_:)))
        longPressGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        longPressGesture.minimumPressDuration = 0.48
        longPressGesture.cancelsTouchesInView = false
        longPressGesture.delegate = self
        canvasView.addGestureRecognizer(longPressGesture)
    }

    func loadPage(
        documentID: UUID,
        metadataURL: URL,
        imagesDirectoryURL: URL,
        pageCanvasSize: CGSize,
        store: LibraryStore?
    ) {
        self.documentID = documentID
        self.metadataURL = metadataURL
        self.imagesDirectoryURL = imagesDirectoryURL
        self.pageCanvasSize = pageCanvasSize
        self.store = store

        loadTask?.cancel()
        loadGeneration += 1
        let expectedGen = loadGeneration

        selectedAttachmentID = nil
        attachments = []
        ensureLayerOrder()
        canvasLayerView.setAttachments([], imagesDirectoryURL: imagesDirectoryURL, zoomScale: canvasView?.zoomScale ?? 1.0)
        selectionHUDView.update(selectedAttachment: nil, canvasView: canvasView, pageCanvasSize: pageCanvasSize)

        loadTask = Task { [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) {
                LibraryStore.readPageImages(at: metadataURL)
            }.value

            guard let self,
                  !Task.isCancelled,
                  self.loadGeneration == expectedGen else {
                return
            }

            self.attachments = loaded.sorted { $0.zIndex < $1.zIndex }
            self.ensureLayerOrder()
            self.canvasLayerView.setAttachments(
                self.attachments,
                imagesDirectoryURL: imagesDirectoryURL,
                zoomScale: self.canvasView?.zoomScale ?? 1.0
            )
            self.selectionHUDView.update(
                selectedAttachment: self.selectedAttachment,
                canvasView: self.canvasView,
                pageCanvasSize: self.pageCanvasSize
            )
        }
    }

    func updatePageCanvasSize(_ newSize: CGSize) {
        pageCanvasSize = newSize
        selectionHUDView.update(
            selectedAttachment: selectedAttachment,
            canvasView: canvasView,
            pageCanvasSize: newSize
        )
    }

    func ensureLayerOrder() {
        guard let canvasView, let backgroundView else { return }
        if canvasLayerView.superview !== canvasView {
            canvasView.insertSubview(canvasLayerView, aboveSubview: backgroundView)
        } else {
            // Keep canvasLayerView right above backgroundView (index 1) and below PencilKit ink views
            if let bgIdx = canvasView.subviews.firstIndex(of: backgroundView),
               let layerIdx = canvasView.subviews.firstIndex(of: canvasLayerView),
               layerIdx != bgIdx + 1 {
                canvasView.insertSubview(canvasLayerView, aboveSubview: backgroundView)
            }
        }
    }

    func syncLayout() {
        guard let canvasView else { return }
        canvasLayerView.syncZoomScale(canvasView.zoomScale)
        selectionHUDView.syncOverlayPositions()
    }

    func cancelPendingWork() {
        loadTask?.cancel()
        loadTask = nil
    }

    func deselect() {
        selectAttachment(nil)
    }

    /// Saves one or more newly picked/scanned images to local disk asynchronously and places them onto the active page.
    func insertImages(_ images: [UIImage]) {
        guard !images.isEmpty,
              let store,
              let documentID,
              let metadataURL,
              let imagesDirectoryURL else {
            return
        }

        let targetCanvasSize = pageCanvasSize
        let currentGen = loadGeneration

        Task { [weak self] in
            var newlyCreated: [PageImageAttachment] = []
            guard let self else { return }
            var nextZ = (self.attachments.map(\.zIndex).max() ?? -1) + 1

            for (idx, image) in images.enumerated() {
                if let saved = await store.savePageImageAsset(image, documentID: documentID) {
                    let attachment = PageImageAttachment.makeDefaultPlacement(
                        fileName: saved.fileName,
                        imagePixelSize: saved.pixelSize,
                        canvasSize: targetCanvasSize,
                        offsetIndex: idx,
                        zIndex: nextZ
                    )
                    nextZ += 1
                    self.canvasLayerView.cacheImage(image, for: saved.fileName)
                    newlyCreated.append(attachment)
                }
            }

            guard !newlyCreated.isEmpty, self.loadGeneration == currentGen else { return }

            self.attachments.append(contentsOf: newlyCreated)
            self.persistMetadata(to: metadataURL, documentID: documentID)
            self.ensureLayerOrder()
            self.canvasLayerView.setAttachments(
                self.attachments,
                imagesDirectoryURL: imagesDirectoryURL,
                zoomScale: self.canvasView?.zoomScale ?? 1.0
            )
            // Select the last inserted image immediately so user can move/resize/rotate it right away
            if let last = newlyCreated.last {
                self.selectAttachment(last.id)
            }
        }
    }

    // MARK: - Selection & Mutations

    private var selectedAttachment: PageImageAttachment? {
        guard let id = selectedAttachmentID else { return nil }
        return attachments.first(where: { $0.id == id })
    }

    private func selectAttachment(_ id: UUID?) {
        guard selectedAttachmentID != id else { return }
        selectedAttachmentID = id
        selectionHUDView.update(
            selectedAttachment: selectedAttachment,
            canvasView: canvasView,
            pageCanvasSize: pageCanvasSize
        )
    }

    private func applyUpdatedAttachment(_ updated: PageImageAttachment, persist: Bool) {
        guard let idx = attachments.firstIndex(where: { $0.id == updated.id }) else { return }
        attachments[idx] = updated
        canvasLayerView.updateGeometry(for: updated, zoomScale: canvasView?.zoomScale ?? 1.0)
        if persist, let metadataURL, let documentID {
            persistMetadata(to: metadataURL, documentID: documentID)
        }
    }

    private func rotateAttachmentBy90(id: UUID) {
        guard let idx = attachments.firstIndex(where: { $0.id == id }) else { return }
        var item = attachments[idx]
        item.rotationRadians += .pi * 0.5
        if item.rotationRadians >= .pi * 2 {
            item.rotationRadians -= .pi * 2
        }
        attachments[idx] = item
        canvasLayerView.updateGeometry(for: item, zoomScale: canvasView?.zoomScale ?? 1.0)
        selectionHUDView.update(
            selectedAttachment: item,
            canvasView: canvasView,
            pageCanvasSize: pageCanvasSize
        )
        if let metadataURL, let documentID {
            persistMetadata(to: metadataURL, documentID: documentID)
        }
    }

    private func bringAttachmentToFront(id: UUID) {
        guard let idx = attachments.firstIndex(where: { $0.id == id }) else { return }
        let maxZ = attachments.map(\.zIndex).max() ?? 0
        attachments[idx].zIndex = maxZ + 1
        attachments.sort { $0.zIndex < $1.zIndex }
        canvasLayerView.setAttachments(
            attachments,
            imagesDirectoryURL: imagesDirectoryURL,
            zoomScale: canvasView?.zoomScale ?? 1.0
        )
        if let metadataURL, let documentID {
            persistMetadata(to: metadataURL, documentID: documentID)
        }
    }

    private func deleteAttachment(id: UUID) {
        guard let idx = attachments.firstIndex(where: { $0.id == id }) else { return }
        let removed = attachments.remove(at: idx)
        if selectedAttachmentID == id {
            selectedAttachmentID = nil
        }
        if let documentID {
            store?.deletePageImageAsset(fileName: removed.fileName, documentID: documentID)
            if let metadataURL {
                persistMetadata(to: metadataURL, documentID: documentID)
            }
        }
        canvasLayerView.setAttachments(
            attachments,
            imagesDirectoryURL: imagesDirectoryURL,
            zoomScale: canvasView?.zoomScale ?? 1.0
        )
        selectionHUDView.update(
            selectedAttachment: nil,
            canvasView: canvasView,
            pageCanvasSize: pageCanvasSize
        )
    }

    private func persistMetadata(to metadataURL: URL, documentID: UUID) {
        store?.savePageImagesMetadata(attachments, to: metadataURL, documentID: documentID)
    }

    // MARK: - Hit Testing & Finger Gestures

    @objc private func handleCanvasFingerTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, let canvasView else { return }
        let zoom = max(canvasView.zoomScale, 0.01)
        let pt = gesture.location(in: canvasView)
        let canvasPt = CGPoint(x: pt.x / zoom, y: pt.y / zoom)

        if let hit = hitTestAttachment(at: canvasPt) {
            selectAttachment(hit.id)
        } else if selectedAttachmentID != nil {
            selectAttachment(nil)
        }
    }

    @objc private func handleCanvasLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let canvasView else { return }
        let zoom = max(canvasView.zoomScale, 0.01)
        let pt = gesture.location(in: canvasView)
        let canvasPt = CGPoint(x: pt.x / zoom, y: pt.y / zoom)

        guard let hit = hitTestAttachment(at: canvasPt) else { return }
        selectAttachment(hit.id)

        let haptic = UIImpactFeedbackGenerator(style: .medium)
        haptic.impactOccurred()

        presentContextActions(for: hit, sourcePointInCanvas: pt, canvasView: canvasView)
    }

    private func hitTestAttachment(at canvasPoint: CGPoint) -> PageImageAttachment? {
        // Test topmost z-order first, transforming test point into each image's local unrotated rect
        for item in attachments.sorted(by: { $0.zIndex > $1.zIndex }) {
            let dx = canvasPoint.x - item.centerX
            let dy = canvasPoint.y - item.centerY
            let cosA = cos(-item.rotationRadians)
            let sinA = sin(-item.rotationRadians)
            let localX = dx * cosA - dy * sinA
            let localY = dx * sinA + dy * cosA
            if abs(localX) <= item.width * 0.5 && abs(localY) <= item.height * 0.5 {
                return item
            }
        }
        return nil
    }

    private func presentContextActions(
        for attachment: PageImageAttachment,
        sourcePointInCanvas: CGPoint,
        canvasView: PKCanvasView
    ) {
        guard let presenter = findTopViewController(from: hostView) else { return }
        let alert = UIAlertController(title: "Görsel İşlemleri", message: nil, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "90° Döndür", style: .default) { [weak self] _ in
            self?.rotateAttachmentBy90(id: attachment.id)
        })
        alert.addAction(UIAlertAction(title: "Öne Getir", style: .default) { [weak self] _ in
            self?.bringAttachmentToFront(id: attachment.id)
        })
        alert.addAction(UIAlertAction(title: "Görseli Sil", style: .destructive) { [weak self] _ in
            self?.deleteAttachment(id: attachment.id)
        })
        alert.addAction(UIAlertAction(title: "Vazgeç", style: .cancel))

        if let popover = alert.popoverPresentationController {
            popover.sourceView = canvasView
            popover.sourceRect = CGRect(origin: sourcePointInCanvas, size: CGSize(width: 1, height: 1))
        }
        presenter.present(alert, animated: true)
    }

    private func findTopViewController(from view: UIView?) -> UIViewController? {
        var responder: UIResponder? = view
        while let current = responder {
            if let vc = current as? UIViewController {
                var top = vc
                while let presented = top.presentedViewController {
                    top = presented
                }
                return top
            }
            responder = current.next
        }
        return nil
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
