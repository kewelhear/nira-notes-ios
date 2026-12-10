import PencilKit
import UIKit

/// Shared in-app + system clipboard helper for copying, cutting, and pasting images across pages and documents.
@MainActor
final class PageImageClipboard {
    static let shared = PageImageClipboard()

    private(set) var image: UIImage?
    private(set) var preferredCanvasSize: CGSize?

    private init() {}

    func copy(image: UIImage, preferredCanvasSize: CGSize? = nil) {
        self.image = image
        self.preferredCanvasSize = preferredCanvasSize
        UIPasteboard.general.image = image
    }

    func pasteablePayload() -> (image: UIImage, preferredCanvasSize: CGSize?)? {
        if let systemImage = UIPasteboard.general.image {
            if let inApp = image,
               inApp.size == systemImage.size,
               let preferredCanvasSize {
                return (inApp, preferredCanvasSize)
            }
            return (systemImage, nil)
        }
        if let inApp = image {
            return (inApp, preferredCanvasSize)
        }
        return nil
    }

    var hasPasteableImage: Bool {
        image != nil || UIPasteboard.general.hasImages
    }
}

/// Passive layer placed inside `PageSlotView` directly above the paper/PDF background and below PencilKit ink.
/// Displays all persisted `PageImageAttachment` items cleanly with zero borders or chrome when unselected.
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

    func cachedImage(for fileName: String) -> UIImage? {
        imageCache[fileName]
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

/// Clean iPadOS-style selection frame, 4 corner resize handles, floating action menu
/// (Kopyala / Kes / Çoğalt / Sil), and empty-page "Yapıştır" pill overlaid above `PKCanvasView`
/// with full pass-through hit-testing so drawing and scrolling are never blocked.
final class PageImageSelectionHUDView: UIView, UIGestureRecognizerDelegate {
    private enum CornerHandle: Int, CaseIterable {
        case topLeft = 0
        case topRight = 1
        case bottomRight = 2
        case bottomLeft = 3
    }

    var onAttachmentTransformed: ((PageImageAttachment, Bool) -> Void)?
    var onCopy: ((UUID) -> Void)?
    var onCut: ((UUID) -> Void)?
    var onDuplicate: ((UUID) -> Void)?
    var onDelete: ((UUID) -> Void)?
    var onPasteAtPoint: ((CGPoint) -> Void)?

    private weak var canvasView: PKCanvasView?
    private var selectedAttachment: PageImageAttachment?
    private var pageCanvasSize: CGSize = PageOrientation.portrait.pageSize
    private var pendingPastePoint: CGPoint?

    // Selection visual elements
    private let selectionBoxView = UIView()
    private let borderLayer = CAShapeLayer()
    private var cornerHandles: [CornerHandle: UIView] = [:]

    // Floating iPadOS-style action pill (Kopyala | Kes | Çoğalt | Sil)
    private let actionBarShadowWrapper = UIView()
    private let actionBarContainer = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
    private let actionStack = UIStackView()

    // Floating iPadOS-style empty-page Paste pill ("Yapıştır")
    private let pasteBarShadowWrapper = UIView()
    private let pasteBarContainer = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
    private let pasteButton = UIButton(type: .system)

    // Drag tracking state
    private var dragStartAttachment: PageImageAttachment?
    private var dragStartCanvasPoint: CGPoint = .zero
    private var dragStartCornerDistance: CGFloat = 1.0
    private var pinchStartAttachment: PageImageAttachment?
    private var rotationStartAttachment: PageImageAttachment?

    private let handleSize: CGFloat = 20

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

        // Thin modern selection border
        selectionBoxView.backgroundColor = .clear
        selectionBoxView.isHidden = true
        selectionBoxView.layer.zPosition = 50
        borderLayer.fillColor = UIColor.clear.cgColor
        borderLayer.strokeColor = UIColor.systemBlue.cgColor
        borderLayer.lineWidth = 1.75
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

        // 4 clean corner resize handles
        for corner in CornerHandle.allCases {
            let handle = UIView(frame: CGRect(x: 0, y: 0, width: handleSize, height: handleSize))
            handle.backgroundColor = .white
            handle.layer.cornerRadius = handleSize * 0.5
            handle.layer.borderColor = UIColor.systemBlue.cgColor
            handle.layer.borderWidth = 2.0
            handle.layer.shadowColor = UIColor.black.cgColor
            handle.layer.shadowOpacity = 0.22
            handle.layer.shadowRadius = 3
            handle.layer.shadowOffset = CGSize(width: 0, height: 1)
            handle.layer.zPosition = 100
            handle.tag = corner.rawValue
            handle.isHidden = true

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleCornerResizePan(_:)))
            pan.maximumNumberOfTouches = 1
            handle.addGestureRecognizer(pan)

            addSubview(handle)
            cornerHandles[corner] = handle
        }

        // Floating iPadOS action menu pill (Kopyala | Kes | Çoğalt | Sil)
        actionBarShadowWrapper.backgroundColor = .clear
        actionBarShadowWrapper.layer.shadowColor = UIColor.black.cgColor
        actionBarShadowWrapper.layer.shadowOpacity = 0.18
        actionBarShadowWrapper.layer.shadowRadius = 12
        actionBarShadowWrapper.layer.shadowOffset = CGSize(width: 0, height: 4)
        actionBarShadowWrapper.layer.zPosition = 200
        actionBarShadowWrapper.isHidden = true

        actionBarContainer.layer.cornerRadius = 14
        actionBarContainer.clipsToBounds = true
        actionBarContainer.layer.borderColor = UIColor.separator.withAlphaComponent(0.35).cgColor
        actionBarContainer.layer.borderWidth = 0.5
        actionBarContainer.translatesAutoresizingMaskIntoConstraints = false
        actionBarShadowWrapper.addSubview(actionBarContainer)
        NSLayoutConstraint.activate([
            actionBarContainer.topAnchor.constraint(equalTo: actionBarShadowWrapper.topAnchor),
            actionBarContainer.bottomAnchor.constraint(equalTo: actionBarShadowWrapper.bottomAnchor),
            actionBarContainer.leadingAnchor.constraint(equalTo: actionBarShadowWrapper.leadingAnchor),
            actionBarContainer.trailingAnchor.constraint(equalTo: actionBarShadowWrapper.trailingAnchor)
        ])

        actionStack.axis = .horizontal
        actionStack.spacing = 0
        actionStack.alignment = .center
        actionStack.translatesAutoresizingMaskIntoConstraints = false
        actionBarContainer.contentView.addSubview(actionStack)
        NSLayoutConstraint.activate([
            actionStack.topAnchor.constraint(equalTo: actionBarContainer.contentView.topAnchor, constant: 2),
            actionStack.bottomAnchor.constraint(equalTo: actionBarContainer.contentView.bottomAnchor, constant: -2),
            actionStack.leadingAnchor.constraint(equalTo: actionBarContainer.contentView.leadingAnchor, constant: 4),
            actionStack.trailingAnchor.constraint(equalTo: actionBarContainer.contentView.trailingAnchor, constant: -4)
        ])

        actionStack.addArrangedSubview(makeMenuActionButton(
            title: "Kopyala",
            tint: .label,
            action: #selector(didTapCopy)
        ))
        actionStack.addArrangedSubview(makeVerticalDivider())
        actionStack.addArrangedSubview(makeMenuActionButton(
            title: "Kes",
            tint: .label,
            action: #selector(didTapCut)
        ))
        actionStack.addArrangedSubview(makeVerticalDivider())
        actionStack.addArrangedSubview(makeMenuActionButton(
            title: "Çoğalt",
            tint: .label,
            action: #selector(didTapDuplicate)
        ))
        actionStack.addArrangedSubview(makeVerticalDivider())
        actionStack.addArrangedSubview(makeMenuActionButton(
            title: "Sil",
            tint: .systemRed,
            action: #selector(didTapDelete)
        ))

        addSubview(actionBarShadowWrapper)

        // Floating empty-page Paste menu pill ("Yapıştır")
        pasteBarShadowWrapper.backgroundColor = .clear
        pasteBarShadowWrapper.layer.shadowColor = UIColor.black.cgColor
        pasteBarShadowWrapper.layer.shadowOpacity = 0.18
        pasteBarShadowWrapper.layer.shadowRadius = 10
        pasteBarShadowWrapper.layer.shadowOffset = CGSize(width: 0, height: 3)
        pasteBarShadowWrapper.layer.zPosition = 200
        pasteBarShadowWrapper.isHidden = true

        pasteBarContainer.layer.cornerRadius = 14
        pasteBarContainer.clipsToBounds = true
        pasteBarContainer.layer.borderColor = UIColor.separator.withAlphaComponent(0.35).cgColor
        pasteBarContainer.layer.borderWidth = 0.5
        pasteBarContainer.translatesAutoresizingMaskIntoConstraints = false
        pasteBarShadowWrapper.addSubview(pasteBarContainer)
        NSLayoutConstraint.activate([
            pasteBarContainer.topAnchor.constraint(equalTo: pasteBarShadowWrapper.topAnchor),
            pasteBarContainer.bottomAnchor.constraint(equalTo: pasteBarShadowWrapper.bottomAnchor),
            pasteBarContainer.leadingAnchor.constraint(equalTo: pasteBarShadowWrapper.leadingAnchor),
            pasteBarContainer.trailingAnchor.constraint(equalTo: pasteBarShadowWrapper.trailingAnchor)
        ])

        var pasteConfig = UIButton.Configuration.plain()
        pasteConfig.title = "Yapıştır"
        pasteConfig.image = UIImage(systemName: "doc.on.clipboard")
        pasteConfig.imagePadding = 6
        pasteConfig.baseForegroundColor = .label
        pasteConfig.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        pasteConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.systemFont(ofSize: 13.5, weight: .semibold)
            return out
        }
        pasteButton.configuration = pasteConfig
        pasteButton.translatesAutoresizingMaskIntoConstraints = false
        pasteButton.addTarget(self, action: #selector(didTapPaste), for: .touchUpInside)
        pasteBarContainer.contentView.addSubview(pasteButton)
        NSLayoutConstraint.activate([
            pasteButton.topAnchor.constraint(equalTo: pasteBarContainer.contentView.topAnchor),
            pasteButton.bottomAnchor.constraint(equalTo: pasteBarContainer.contentView.bottomAnchor),
            pasteButton.leadingAnchor.constraint(equalTo: pasteBarContainer.contentView.leadingAnchor),
            pasteButton.trailingAnchor.constraint(equalTo: pasteBarContainer.contentView.trailingAnchor)
        ])

        addSubview(pasteBarShadowWrapper)
    }

    private func makeMenuActionButton(
        title: String,
        tint: UIColor,
        action: Selector
    ) -> UIButton {
        let btn = UIButton(type: .system)
        var config = UIButton.Configuration.plain()
        config.title = title
        config.baseForegroundColor = tint
        config.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 12)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.systemFont(ofSize: 13.5, weight: .semibold)
            return out
        }
        btn.configuration = config
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func makeVerticalDivider() -> UIView {
        let divider = UIView()
        divider.backgroundColor = UIColor.separator.withAlphaComponent(0.35)
        divider.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            divider.widthAnchor.constraint(equalToConstant: 0.75),
            divider.heightAnchor.constraint(equalToConstant: 18)
        ])
        return divider
    }

    /// Returns true if `point` (in this HUD's coordinate space) lands on an active
    /// floating menu pill, corner resize handle, or the selected image frame.
    func containsInteractivePoint(_ point: CGPoint) -> Bool {
        if !pasteBarShadowWrapper.isHidden {
            let pastePt = convert(point, to: pasteBarShadowWrapper)
            if pasteBarShadowWrapper.bounds.insetBy(dx: -8, dy: -8).contains(pastePt) {
                return true
            }
        }

        guard selectedAttachment != nil else { return false }

        if !actionBarShadowWrapper.isHidden {
            let barPt = convert(point, to: actionBarShadowWrapper)
            if actionBarShadowWrapper.bounds.insetBy(dx: -8, dy: -8).contains(barPt) {
                return true
            }
        }

        for handle in cornerHandles.values where !handle.isHidden {
            let hPt = convert(point, to: handle)
            if handle.bounds.insetBy(dx: -16, dy: -16).contains(hPt) {
                return true
            }
        }

        if !selectionBoxView.isHidden {
            let boxPt = convert(point, to: selectionBoxView)
            if selectionBoxView.bounds.insetBy(dx: -6, dy: -6).contains(boxPt) {
                return true
            }
        }

        return false
    }

    /// Pass-through hit testing: only intercept touches directly on the active selection box,
    /// corner handles, floating action pill, or Paste pill.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !pasteBarShadowWrapper.isHidden {
            let pastePt = convert(point, to: pasteBarShadowWrapper)
            if pasteBarShadowWrapper.bounds.insetBy(dx: -4, dy: -4).contains(pastePt) {
                return pasteBarShadowWrapper.hitTest(pastePt, with: event) ?? pasteButton
            }
        }

        guard selectedAttachment != nil else { return nil }

        // Action bar always takes top hit priority
        if !actionBarShadowWrapper.isHidden {
            let barPt = convert(point, to: actionBarShadowWrapper)
            if actionBarShadowWrapper.bounds.insetBy(dx: -4, dy: -4).contains(barPt) {
                return actionBarShadowWrapper.hitTest(barPt, with: event) ?? actionBarShadowWrapper
            }
        }

        // Corner resize handles with generous touch target
        for handle in cornerHandles.values where !handle.isHidden {
            let hPt = convert(point, to: handle)
            if handle.bounds.insetBy(dx: -14, dy: -14).contains(hPt) {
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
        if selectedAttachment != nil {
            hidePasteMenu()
        }
        syncOverlayPositions()
    }

    func showPasteMenu(at canvasPoint: CGPoint, pageCanvasSize: CGSize) {
        self.pageCanvasSize = pageCanvasSize
        self.pendingPastePoint = canvasPoint

        let fitted = pasteBarShadowWrapper.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let pillSize = CGSize(width: max(fitted.width, 106), height: max(fitted.height, 36))

        let minX = pillSize.width * 0.5 + 10
        let maxX = max(bounds.width - pillSize.width * 0.5 - 10, minX)
        let clampedX = min(max(canvasPoint.x, minX), maxX)
        var pillY = canvasPoint.y - 34
        if pillY < 26 {
            pillY = min(canvasPoint.y + 34, max(bounds.height - 26, 26))
        }

        pasteBarShadowWrapper.bounds = CGRect(origin: .zero, size: pillSize)
        pasteBarShadowWrapper.center = CGPoint(x: clampedX, y: pillY)
        pasteBarShadowWrapper.isHidden = false
        pasteBarShadowWrapper.alpha = 0
        pasteBarShadowWrapper.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseOut]) {
            self.pasteBarShadowWrapper.alpha = 1
            self.pasteBarShadowWrapper.transform = .identity
        }
    }

    func hidePasteMenu() {
        pendingPastePoint = nil
        pasteBarShadowWrapper.isHidden = true
    }

    var isPasteMenuVisible: Bool {
        !pasteBarShadowWrapper.isHidden
    }

    func syncOverlayPositions() {
        guard let attachment = selectedAttachment else {
            selectionBoxView.isHidden = true
            actionBarShadowWrapper.isHidden = true
            for handle in cornerHandles.values { handle.isHidden = true }
            return
        }

        // HUD lives directly inside the canonical 1x PageSlotView, so attachment coordinates map 1:1
        let centerInHUD = CGPoint(x: attachment.centerX, y: attachment.centerY)
        let scaledW = attachment.width
        let scaledH = attachment.height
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

        // Position clean floating iPadOS menu pill above (or below if near top edge) the selection
        let fitted = actionBarShadowWrapper.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let barSize = CGSize(width: max(fitted.width, 250), height: max(fitted.height, 36))

        let minY = min(
            cornerCoords[.topLeft]!.y,
            cornerCoords[.topRight]!.y,
            cornerCoords[.bottomLeft]!.y,
            cornerCoords[.bottomRight]!.y
        )
        let maxY = max(
            cornerCoords[.topLeft]!.y,
            cornerCoords[.topRight]!.y,
            cornerCoords[.bottomLeft]!.y,
            cornerCoords[.bottomRight]!.y
        )

        var barY = minY - 30
        if barY < 28 {
            barY = min(maxY + 32, max(bounds.height - 28, 28))
        }
        let minX = barSize.width * 0.5 + 10
        let maxX = max(bounds.width - barSize.width * 0.5 - 10, minX)
        let barX = min(max(centerInHUD.x, minX), maxX)

        actionBarShadowWrapper.isHidden = false
        actionBarShadowWrapper.bounds = CGRect(origin: .zero, size: barSize)
        actionBarShadowWrapper.center = CGPoint(x: barX, y: barY)
    }

    // MARK: - Gestures

    @objc private func handleBodyPan(_ gesture: UIPanGestureRecognizer) {
        guard var current = selectedAttachment else { return }

        switch gesture.state {
        case .began:
            dragStartAttachment = current
            dragStartCanvasPoint = gesture.location(in: self)

        case .changed:
            guard let start = dragStartAttachment else { return }
            let canvasPt = gesture.location(in: self)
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
        guard var current = selectedAttachment else { return }
        let canvasPt = gesture.location(in: self)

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

    // MARK: - Floating Menu Actions

    @objc private func didTapCopy() {
        guard let id = selectedAttachment?.id else { return }
        onCopy?(id)
    }

    @objc private func didTapCut() {
        guard let id = selectedAttachment?.id else { return }
        onCut?(id)
    }

    @objc private func didTapDuplicate() {
        guard let id = selectedAttachment?.id else { return }
        onDuplicate?(id)
    }

    @objc private func didTapDelete() {
        guard let id = selectedAttachment?.id else { return }
        onDelete?(id)
    }

    @objc private func didTapPaste() {
        guard let pt = pendingPastePoint else { return }
        hidePasteMenu()
        onPasteAtPoint?(pt)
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

/// Shared coordinator managing page image loading, placement, clean long-press (~0.35s) selection,
/// floating Copy/Cut/Duplicate/Delete menu, empty-page Paste menu, and persistence for Notebook & PDF editors.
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

    private weak var tapGestureRecognizer: UITapGestureRecognizer?
    private weak var longPressGestureRecognizer: UILongPressGestureRecognizer?
    private var lastMenuOpenedAt: Date = .distantPast

    func attach(
        to hostView: UIView,
        canvasView: PKCanvasView,
        above backgroundView: UIView
    ) {
        self.hostView = hostView
        self.canvasView = canvasView
        self.backgroundView = backgroundView

        let layerParent = backgroundView.superview ?? hostView
        layerParent.insertSubview(canvasLayerView, aboveSubview: backgroundView)

        selectionHUDView.translatesAutoresizingMaskIntoConstraints = false
        selectionHUDView.layer.zPosition = 500
        hostView.addSubview(selectionHUDView)
        NSLayoutConstraint.activate([
            selectionHUDView.topAnchor.constraint(equalTo: hostView.topAnchor),
            selectionHUDView.leadingAnchor.constraint(equalTo: hostView.leadingAnchor),
            selectionHUDView.trailingAnchor.constraint(equalTo: hostView.trailingAnchor),
            selectionHUDView.bottomAnchor.constraint(equalTo: hostView.bottomAnchor)
        ])
        hostView.bringSubviewToFront(selectionHUDView)

        selectionHUDView.onAttachmentTransformed = { [weak self] updated, shouldPersist in
            self?.applyUpdatedAttachment(updated, persist: shouldPersist)
        }
        selectionHUDView.onCopy = { [weak self] id in
            self?.copyAttachment(id: id)
        }
        selectionHUDView.onCut = { [weak self] id in
            self?.cutAttachment(id: id)
        }
        selectionHUDView.onDuplicate = { [weak self] id in
            self?.duplicateAttachment(id: id)
        }
        selectionHUDView.onDelete = { [weak self] id in
            self?.deleteAttachment(id: id)
        }
        selectionHUDView.onPasteAtPoint = { [weak self] point in
            self?.pasteImage(at: point)
        }

        // Finger-only long press (~0.35 s) selects an image (or shows Paste pill on empty page space).
        // Triggers strictly on `.began` so lifting the finger never closes the menu.
        let longPressGesture = UILongPressGestureRecognizer(target: self, action: #selector(handleCanvasLongPress(_:)))
        longPressGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        longPressGesture.minimumPressDuration = 0.35
        longPressGesture.cancelsTouchesInView = false
        longPressGesture.delegate = self
        canvasView.addGestureRecognizer(longPressGesture)
        self.longPressGestureRecognizer = longPressGesture

        // Single finger tap on empty page dismisses active selection or Paste pill cleanly.
        // Requires longPressGesture to fail so finger lift after a long press NEVER triggers dismissal.
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleCanvasFingerTap(_:)))
        tapGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        tapGesture.cancelsTouchesInView = false
        tapGesture.delaysTouchesBegan = false
        tapGesture.delaysTouchesEnded = false
        tapGesture.require(toFail: longPressGesture)
        tapGesture.delegate = self
        canvasView.addGestureRecognizer(tapGesture)
        self.tapGestureRecognizer = tapGesture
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
        selectionHUDView.hidePasteMenu()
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
        if let backgroundView, let parent = backgroundView.superview {
            if canvasLayerView.superview !== parent {
                parent.insertSubview(canvasLayerView, aboveSubview: backgroundView)
            } else if let bgIdx = parent.subviews.firstIndex(of: backgroundView),
                      let layerIdx = parent.subviews.firstIndex(of: canvasLayerView),
                      layerIdx != bgIdx + 1 {
                parent.insertSubview(canvasLayerView, aboveSubview: backgroundView)
            }
        }
        // Always keep selection HUD (4 corner handles + floating Copy/Cut/Duplicate/Delete/Paste menus) topmost
        if let hostView, selectionHUDView.superview === hostView {
            hostView.bringSubviewToFront(selectionHUDView)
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

    func deselect(force: Bool = false) {
        if !force {
            guard Date().timeIntervalSince(lastMenuOpenedAt) > 0.4 else { return }
        }
        selectionHUDView.hidePasteMenu()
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
            if let last = newlyCreated.last {
                self.selectAttachment(last.id)
            }
        }
    }

    // MARK: - Selection & Copy / Cut / Duplicate / Paste / Delete

    private var selectedAttachment: PageImageAttachment? {
        guard let id = selectedAttachmentID else { return nil }
        return attachments.first(where: { $0.id == id })
    }

    private func selectAttachment(_ id: UUID?) {
        if id != nil {
            lastMenuOpenedAt = Date()
            if let hostView, selectionHUDView.superview === hostView {
                hostView.bringSubviewToFront(selectionHUDView)
            }
        }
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

    private func resolveImage(for attachment: PageImageAttachment) -> UIImage? {
        if let cached = canvasLayerView.cachedImage(for: attachment.fileName) {
            return cached
        }
        if let dir = imagesDirectoryURL {
            let url = dir.appendingPathComponent(attachment.fileName)
            return UIImage(contentsOfFile: url.path)
        }
        return nil
    }

    private func copyAttachment(id: UUID) {
        guard let item = attachments.first(where: { $0.id == id }),
              let image = resolveImage(for: item) else { return }
        PageImageClipboard.shared.copy(
            image: image,
            preferredCanvasSize: CGSize(width: item.width, height: item.height)
        )
        let haptic = UINotificationFeedbackGenerator()
        haptic.notificationOccurred(.success)
        selectAttachment(nil)
    }

    private func cutAttachment(id: UUID) {
        guard let item = attachments.first(where: { $0.id == id }),
              let image = resolveImage(for: item) else { return }
        PageImageClipboard.shared.copy(
            image: image,
            preferredCanvasSize: CGSize(width: item.width, height: item.height)
        )
        let haptic = UIImpactFeedbackGenerator(style: .light)
        haptic.impactOccurred()
        deleteAttachment(id: id)
    }

    private func duplicateAttachment(id: UUID) {
        guard let item = attachments.first(where: { $0.id == id }),
              let image = resolveImage(for: item),
              let store,
              let documentID,
              let metadataURL,
              let imagesDirectoryURL else {
            return
        }

        let currentGen = loadGeneration
        let targetCanvasSize = pageCanvasSize

        Task { [weak self] in
            guard let self,
                  let saved = await store.savePageImageAsset(image, documentID: documentID),
                  self.loadGeneration == currentGen else {
                return
            }

            let nextZ = (self.attachments.map(\.zIndex).max() ?? -1) + 1
            let marginX = min(item.width * 0.25, 40)
            let marginY = min(item.height * 0.25, 40)
            let newCenterX = min(max(item.centerX + 26, marginX), max(targetCanvasSize.width - marginX, marginX))
            let newCenterY = min(max(item.centerY + 26, marginY), max(targetCanvasSize.height - marginY, marginY))

            let copy = PageImageAttachment(
                id: UUID(),
                fileName: saved.fileName,
                centerX: newCenterX,
                centerY: newCenterY,
                width: item.width,
                height: item.height,
                rotationRadians: item.rotationRadians,
                zIndex: nextZ
            )

            self.canvasLayerView.cacheImage(image, for: saved.fileName)
            self.attachments.append(copy)
            self.persistMetadata(to: metadataURL, documentID: documentID)
            self.ensureLayerOrder()
            self.canvasLayerView.setAttachments(
                self.attachments,
                imagesDirectoryURL: imagesDirectoryURL,
                zoomScale: self.canvasView?.zoomScale ?? 1.0
            )
            self.selectAttachment(copy.id)
        }
    }

    private func pasteImage(at canvasPoint: CGPoint) {
        guard let payload = PageImageClipboard.shared.pasteablePayload(),
              let store,
              let documentID,
              let metadataURL,
              let imagesDirectoryURL else {
            return
        }

        let image = payload.image
        let preferredSize = payload.preferredCanvasSize
        let currentGen = loadGeneration
        let targetCanvasSize = pageCanvasSize

        Task { [weak self] in
            guard let self,
                  let saved = await store.savePageImageAsset(image, documentID: documentID),
                  self.loadGeneration == currentGen else {
                return
            }

            let nextZ = (self.attachments.map(\.zIndex).max() ?? -1) + 1
            var placed = PageImageAttachment.makeDefaultPlacement(
                fileName: saved.fileName,
                imagePixelSize: saved.pixelSize,
                canvasSize: targetCanvasSize,
                offsetIndex: 0,
                zIndex: nextZ
            )
            if let preferredSize, preferredSize.width >= 60, preferredSize.height >= 60 {
                let maxW = targetCanvasSize.width * 0.92
                let maxH = targetCanvasSize.height * 0.92
                let shrink = min(maxW / preferredSize.width, maxH / preferredSize.height, 1.0)
                placed.width = preferredSize.width * shrink
                placed.height = preferredSize.height * shrink
            }

            let marginX = min(placed.width * 0.25, 40)
            let marginY = min(placed.height * 0.25, 40)
            placed.centerX = min(max(canvasPoint.x, marginX), max(targetCanvasSize.width - marginX, marginX))
            placed.centerY = min(max(canvasPoint.y, marginY), max(targetCanvasSize.height - marginY, marginY))

            self.canvasLayerView.cacheImage(image, for: saved.fileName)
            self.attachments.append(placed)
            self.persistMetadata(to: metadataURL, documentID: documentID)
            self.ensureLayerOrder()
            self.canvasLayerView.setAttachments(
                self.attachments,
                imagesDirectoryURL: imagesDirectoryURL,
                zoomScale: self.canvasView?.zoomScale ?? 1.0
            )
            self.selectAttachment(placed.id)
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
        guard gesture.state == .ended else { return }
        // Guard against finger lift from a long-press immediately dismissing the newly opened menu
        guard Date().timeIntervalSince(lastMenuOpenedAt) > 0.4 else { return }
        guard selectedAttachmentID != nil || selectionHUDView.isPasteMenuVisible else { return }

        // Never dismiss if the tap landed on any floating menu button, Paste button, corner handle, or selected image
        let ptInHUD = gesture.location(in: selectionHUDView)
        if selectionHUDView.containsInteractivePoint(ptInHUD) {
            return
        }

        if selectionHUDView.isPasteMenuVisible {
            selectionHUDView.hidePasteMenu()
        }
        if selectedAttachmentID != nil {
            selectAttachment(nil)
        }
    }

    @objc private func handleCanvasLongPress(_ gesture: UILongPressGestureRecognizer) {
        // Strictly open on `.began` ONLY; `.ended` / `.cancelled` on finger release must NEVER dismiss selection or menu.
        guard gesture.state == .began, let hostView else { return }
        let canvasPt = gesture.location(in: hostView)

        if let hit = hitTestAttachment(at: canvasPt) {
            selectionHUDView.hidePasteMenu()
            lastMenuOpenedAt = Date()
            hostView.bringSubviewToFront(selectionHUDView)
            let haptic = UIImpactFeedbackGenerator(style: .light)
            haptic.impactOccurred()
            selectAttachment(hit.id)
        } else {
            // Do not dismiss if user long-pressed directly on an already visible menu button
            let ptInHUD = gesture.location(in: selectionHUDView)
            if selectionHUDView.containsInteractivePoint(ptInHUD) {
                return
            }
            selectAttachment(nil)
            if PageImageClipboard.shared.hasPasteableImage {
                lastMenuOpenedAt = Date()
                hostView.bringSubviewToFront(selectionHUDView)
                let haptic = UIImpactFeedbackGenerator(style: .light)
                haptic.impactOccurred()
                selectionHUDView.showPasteMenu(at: canvasPt, pageCanvasSize: pageCanvasSize)
            }
        }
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

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldReceive touch: UITouch
    ) -> Bool {
        // Never allow background dismiss tap to receive touches landing on floating menu buttons,
        // the Paste pill, corner resize handles, or the selected image body.
        if gestureRecognizer === tapGestureRecognizer {
            let ptInHUD = touch.location(in: selectionHUDView)
            if selectionHUDView.containsInteractivePoint(ptInHUD) {
                return false
            }
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        // NEVER let background tap recognize simultaneously with long press;
        // honors `tapGesture.require(toFail: longPressGesture)` so finger lift cannot dismiss the menu.
        if (gestureRecognizer === tapGestureRecognizer && otherGestureRecognizer === longPressGestureRecognizer)
            || (gestureRecognizer === longPressGestureRecognizer && otherGestureRecognizer === tapGestureRecognizer) {
            return false
        }
        return true
    }
}
