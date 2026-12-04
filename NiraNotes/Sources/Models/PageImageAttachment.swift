import CoreGraphics
import Foundation
import UIKit

enum MediaInsertSource: String, Identifiable, Sendable {
    case photos
    case files
    case documentScanner

    var id: String { rawValue }
}

/// Persistent image item placed on a Notebook or PDF page in canonical page coordinates.
struct PageImageAttachment: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let fileName: String
    var centerX: CGFloat
    var centerY: CGFloat
    var width: CGFloat
    var height: CGFloat
    var rotationRadians: CGFloat
    var zIndex: Int

    init(
        id: UUID = UUID(),
        fileName: String,
        centerX: CGFloat,
        centerY: CGFloat,
        width: CGFloat,
        height: CGFloat,
        rotationRadians: CGFloat = 0,
        zIndex: Int = 0
    ) {
        self.id = id
        self.fileName = fileName
        self.centerX = centerX
        self.centerY = centerY
        self.width = width
        self.height = height
        self.rotationRadians = rotationRadians
        self.zIndex = zIndex
    }

    var center: CGPoint {
        get { CGPoint(x: centerX, y: centerY) }
        set {
            centerX = newValue.x
            centerY = newValue.y
        }
    }

    var size: CGSize {
        get { CGSize(width: width, height: height) }
        set {
            width = newValue.width
            height = newValue.height
        }
    }

    /// Computes a clean centered default placement for a newly inserted image inside `canvasSize`.
    static func makeDefaultPlacement(
        fileName: String,
        imagePixelSize: CGSize,
        canvasSize: CGSize,
        offsetIndex: Int = 0,
        zIndex: Int = 0
    ) -> PageImageAttachment {
        let safeW = max(imagePixelSize.width, 1)
        let safeH = max(imagePixelSize.height, 1)
        let aspect = safeW / safeH

        let maxW = canvasSize.width * 0.62
        let maxH = canvasSize.height * 0.56

        var targetW = maxW
        var targetH = targetW / aspect
        if targetH > maxH {
            targetH = maxH
            targetW = targetH * aspect
        }
        targetW = max(targetW, 120)
        targetH = max(targetH, 120)

        let cascade = CGFloat(offsetIndex % 5) * 24.0
        let cx = min(max(canvasSize.width * 0.5 + cascade, targetW * 0.5 + 16), max(canvasSize.width - targetW * 0.5 - 16, canvasSize.width * 0.5))
        let cy = min(max(canvasSize.height * 0.48 + cascade, targetH * 0.5 + 16), max(canvasSize.height - targetH * 0.5 - 16, canvasSize.height * 0.5))

        return PageImageAttachment(
            fileName: fileName,
            centerX: cx,
            centerY: cy,
            width: targetW,
            height: targetH,
            rotationRadians: 0,
            zIndex: zIndex
        )
    }
}

/// Renders persisted `PageImageAttachment` items losslessly into PDF export and page snapshot contexts,
/// preserving exact position, size, aspect ratio, z-order, and rotation angle.
enum PageImageRenderer {
    nonisolated static func drawAttachments(
        metadataURL: URL,
        imagesDirectoryURL: URL,
        in cgContext: CGContext,
        canvasSize: CGSize,
        targetRect: CGRect
    ) {
        let attachments = LibraryStore.readPageImages(at: metadataURL)
        guard !attachments.isEmpty,
              canvasSize.width > 0,
              canvasSize.height > 0,
              targetRect.width > 0,
              targetRect.height > 0 else {
            return
        }

        let scaleX = targetRect.width / canvasSize.width
        let scaleY = targetRect.height / canvasSize.height
        let sorted = attachments.sorted { $0.zIndex < $1.zIndex }

        for item in sorted {
            let fileURL = imagesDirectoryURL.appendingPathComponent(item.fileName)
            guard let uiImage = UIImage(contentsOfFile: fileURL.path) else { continue }

            let mappedCenterX = targetRect.minX + item.centerX * scaleX
            let mappedCenterY = targetRect.minY + item.centerY * scaleY
            let mappedWidth = item.width * scaleX
            let mappedHeight = item.height * scaleY
            let drawRect = CGRect(
                x: -mappedWidth * 0.5,
                y: -mappedHeight * 0.5,
                width: mappedWidth,
                height: mappedHeight
            )

            cgContext.saveGState()
            cgContext.interpolationQuality = .high
            cgContext.translateBy(x: mappedCenterX, y: mappedCenterY)
            if abs(item.rotationRadians) > 0.0001 {
                cgContext.rotate(by: item.rotationRadians)
            }
            UIGraphicsPushContext(cgContext)
            uiImage.draw(in: drawRect)
            UIGraphicsPopContext()
            cgContext.restoreGState()
        }
    }
}
