import CoreGraphics
import UIKit

enum PaperTemplateRenderer {
    /// Renders paper background color and crisp vector stationery template edge-to-edge across `rect`,
    /// honoring customizable spacing (`12...60 pt`) and line visibility opacity on any page size
    /// (A4, A3, A5, B5, US Letter, 16:9, Portrait & Landscape) for both live `CATiledLayer` and PDF export.
    static func draw(
        in context: CGContext,
        rect: CGRect,
        pageSize: CGSize,
        color: PaperColor,
        template: PaperTemplate,
        spacing: CGFloat = PaperTemplateStyle.defaultSpacing,
        lineOpacity: PaperLineOpacity = .medium
    ) {
        guard rect.width > 0, rect.height > 0, pageSize.width > 0, pageSize.height > 0 else {
            return
        }

        let clampedSpacing = min(max(spacing, PaperTemplateStyle.minSpacing), PaperTemplateStyle.maxSpacing)

        context.saveGState()
        context.clip(to: rect)

        // Fill base paper color across the clipped area
        let visibleFill = context.boundingBoxOfClipPath.isEmpty ? rect : context.boundingBoxOfClipPath
        context.setFillColor(color.uiColor.cgColor)
        context.fill(visibleFill)

        let scaleX = rect.width / pageSize.width
        let scaleY = rect.height / pageSize.height
        let scale = min(scaleX, scaleY)

        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: scaleX, y: scaleY)

        let pageBounds = CGRect(origin: .zero, size: pageSize)
        let clipInPage: CGRect
        let rawClip = context.boundingBoxOfClipPath
        if rawClip.isEmpty || rawClip.isInfinite || rawClip.isNull {
            clipInPage = pageBounds
        } else {
            clipInPage = rawClip.intersection(pageBounds)
        }
        guard !clipInPage.isEmpty else {
            context.restoreGState()
            return
        }

        // Keep strokes legible both in tiny thumbnails and zoomed-in canvases
        let baseStrokeWidth = max(0.75, 0.85 / max(scale, 0.25))
        let hairlineWidth = max(0.45, 0.5 / max(scale, 0.25))

        switch template {
        case .blank:
            break

        case .lined:
            drawLined(
                in: context,
                pageSize: pageSize,
                clipRect: clipInPage,
                color: color,
                spacing: clampedSpacing,
                lineOpacity: lineOpacity,
                lineWidth: baseStrokeWidth
            )

        case .grid:
            drawGrid(
                in: context,
                pageSize: pageSize,
                clipRect: clipInPage,
                color: color,
                spacing: clampedSpacing,
                lineOpacity: lineOpacity,
                lineWidth: baseStrokeWidth
            )

        case .millimeter:
            drawMillimeter(
                in: context,
                pageSize: pageSize,
                clipRect: clipInPage,
                color: color,
                majorSpacing: clampedSpacing,
                lineOpacity: lineOpacity,
                hairlineWidth: hairlineWidth,
                baseStrokeWidth: baseStrokeWidth
            )

        case .dotted:
            drawDotted(
                in: context,
                pageSize: pageSize,
                clipRect: clipInPage,
                color: color,
                spacing: clampedSpacing,
                lineOpacity: lineOpacity,
                scale: scale
            )

        case .cornell:
            drawCornell(
                in: context,
                pageSize: pageSize,
                color: color,
                spacing: clampedSpacing,
                lineOpacity: lineOpacity,
                lineWidth: baseStrokeWidth
            )
        }

        context.restoreGState()
    }

    static func draw(
        in context: CGContext,
        rect: CGRect,
        style: PaperTemplateStyle
    ) {
        draw(
            in: context,
            rect: rect,
            pageSize: style.pageSize,
            color: style.paperColor,
            template: style.paperTemplate,
            spacing: style.clampedSpacing,
            lineOpacity: style.lineOpacity
        )
    }

    // MARK: - Edge-to-Edge Stride Templates

    private static func drawLined(
        in context: CGContext,
        pageSize: CGSize,
        clipRect: CGRect,
        color: PaperColor,
        spacing: CGFloat,
        lineOpacity: PaperLineOpacity,
        lineWidth: CGFloat
    ) {
        let topHeader: CGFloat = min(max(spacing * 2.0, 54), pageSize.height * 0.12)
        let leftMarginX: CGFloat = min(78, pageSize.width * 0.10)

        // Horizontal ruled lines spanning edge-to-edge all the way to the bottom of the page
        context.setStrokeColor(color.scaledColor(color.lineUIColor, opacity: lineOpacity).cgColor)
        context.setLineWidth(lineWidth)
        context.beginPath()

        let startX = max(0, clipRect.minX - 2)
        let endX = min(pageSize.width, clipRect.maxX + 2)
        for y in stride(from: topHeader, through: pageSize.height, by: spacing) {
            if y < clipRect.minY - lineWidth || y > clipRect.maxY + lineWidth { continue }
            context.move(to: CGPoint(x: startX, y: y))
            context.addLine(to: CGPoint(x: endX, y: y))
        }
        context.strokePath()

        // Vertical margin accent line spanning full page height
        if leftMarginX >= clipRect.minX - lineWidth * 2 && leftMarginX <= clipRect.maxX + lineWidth * 2 {
            context.setStrokeColor(color.scaledColor(color.marginLineUIColor, opacity: lineOpacity).cgColor)
            context.setLineWidth(lineWidth * 1.15)
            context.beginPath()
            context.move(to: CGPoint(x: leftMarginX, y: max(0, clipRect.minY - 2)))
            context.addLine(to: CGPoint(x: leftMarginX, y: min(pageSize.height, clipRect.maxY + 2)))
            context.strokePath()
        }
    }

    private static func drawGrid(
        in context: CGContext,
        pageSize: CGSize,
        clipRect: CGRect,
        color: PaperColor,
        spacing: CGFloat,
        lineOpacity: PaperLineOpacity,
        lineWidth: CGFloat
    ) {
        context.setStrokeColor(color.scaledColor(color.lineUIColor, opacity: lineOpacity).cgColor)
        context.setLineWidth(lineWidth)
        context.beginPath()

        let minX = max(0, clipRect.minX - 2)
        let maxX = min(pageSize.width, clipRect.maxX + 2)
        let minY = max(0, clipRect.minY - 2)
        let maxY = min(pageSize.height, clipRect.maxY + 2)

        // Vertical grid lines spanning full width and full height (edge-to-edge)
        for x in stride(from: spacing, through: pageSize.width, by: spacing) {
            if x < clipRect.minX - lineWidth || x > clipRect.maxX + lineWidth { continue }
            context.move(to: CGPoint(x: x, y: minY))
            context.addLine(to: CGPoint(x: x, y: maxY))
        }

        // Horizontal grid lines spanning full width and full height (edge-to-edge)
        for y in stride(from: spacing, through: pageSize.height, by: spacing) {
            if y < clipRect.minY - lineWidth || y > clipRect.maxY + lineWidth { continue }
            context.move(to: CGPoint(x: minX, y: y))
            context.addLine(to: CGPoint(x: maxX, y: y))
        }

        context.strokePath()
    }

    private static func drawMillimeter(
        in context: CGContext,
        pageSize: CGSize,
        clipRect: CGRect,
        color: PaperColor,
        majorSpacing: CGFloat,
        lineOpacity: PaperLineOpacity,
        hairlineWidth: CGFloat,
        baseStrokeWidth: CGFloat
    ) {
        let subdivisions = 5
        let minorStep = max(majorSpacing / CGFloat(subdivisions), 2.4)

        let minX = max(0, clipRect.minX - 2)
        let maxX = min(pageSize.width, clipRect.maxX + 2)
        let minY = max(0, clipRect.minY - 2)
        let maxY = min(pageSize.height, clipRect.maxY + 2)

        let firstCol = max(0, Int(floor((clipRect.minX - baseStrokeWidth) / minorStep)))
        let lastCol = min(Int(ceil(pageSize.width / minorStep)), Int(ceil((clipRect.maxX + baseStrokeWidth) / minorStep)))
        let firstRow = max(0, Int(floor((clipRect.minY - baseStrokeWidth) / minorStep)))
        let lastRow = min(Int(ceil(pageSize.height / minorStep)), Int(ceil((clipRect.maxY + baseStrokeWidth) / minorStep)))

        // 1. Fine subdivision lines (edge-to-edge)
        context.setStrokeColor(
            color.scaledColor(color.lineUIColor.withAlphaComponent(0.35), opacity: lineOpacity).cgColor
        )
        context.setLineWidth(hairlineWidth)
        context.beginPath()
        if firstCol <= lastCol {
            for col in firstCol...lastCol where col % subdivisions != 0 {
                let x = CGFloat(col) * minorStep
                if x > pageSize.width { break }
                context.move(to: CGPoint(x: x, y: minY))
                context.addLine(to: CGPoint(x: x, y: maxY))
            }
        }
        if firstRow <= lastRow {
            for row in firstRow...lastRow where row % subdivisions != 0 {
                let y = CGFloat(row) * minorStep
                if y > pageSize.height { break }
                context.move(to: CGPoint(x: minX, y: y))
                context.addLine(to: CGPoint(x: maxX, y: y))
            }
        }
        context.strokePath()

        // 2. Medium 5-subdivision lines
        context.setStrokeColor(
            color.scaledColor(color.lineUIColor.withAlphaComponent(0.75), opacity: lineOpacity).cgColor
        )
        context.setLineWidth(baseStrokeWidth * 0.9)
        context.beginPath()
        if firstCol <= lastCol {
            for col in firstCol...lastCol where col % subdivisions == 0 && col % (subdivisions * 2) != 0 {
                let x = CGFloat(col) * minorStep
                if x > pageSize.width { break }
                context.move(to: CGPoint(x: x, y: minY))
                context.addLine(to: CGPoint(x: x, y: maxY))
            }
        }
        if firstRow <= lastRow {
            for row in firstRow...lastRow where row % subdivisions == 0 && row % (subdivisions * 2) != 0 {
                let y = CGFloat(row) * minorStep
                if y > pageSize.height { break }
                context.move(to: CGPoint(x: minX, y: y))
                context.addLine(to: CGPoint(x: maxX, y: y))
            }
        }
        context.strokePath()

        // 3. Major 10-subdivision accent lines
        context.setStrokeColor(color.scaledColor(color.majorLineUIColor, opacity: lineOpacity).cgColor)
        context.setLineWidth(baseStrokeWidth * 1.25)
        context.beginPath()
        if firstCol <= lastCol {
            for col in firstCol...lastCol where col % (subdivisions * 2) == 0 {
                let x = CGFloat(col) * minorStep
                if x > pageSize.width { break }
                context.move(to: CGPoint(x: x, y: minY))
                context.addLine(to: CGPoint(x: x, y: maxY))
            }
        }
        if firstRow <= lastRow {
            for row in firstRow...lastRow where row % (subdivisions * 2) == 0 {
                let y = CGFloat(row) * minorStep
                if y > pageSize.height { break }
                context.move(to: CGPoint(x: minX, y: y))
                context.addLine(to: CGPoint(x: maxX, y: y))
            }
        }
        context.strokePath()
    }

    private static func drawDotted(
        in context: CGContext,
        pageSize: CGSize,
        clipRect: CGRect,
        color: PaperColor,
        spacing: CGFloat,
        lineOpacity: PaperLineOpacity,
        scale: CGFloat
    ) {
        let radius = max(1.35, 1.35 / max(scale, 0.25))
        let diameter = radius * 2

        context.setFillColor(color.scaledColor(color.majorLineUIColor, opacity: lineOpacity).cgColor)

        for y in stride(from: spacing, through: pageSize.height - radius, by: spacing) {
            if y < clipRect.minY - diameter || y > clipRect.maxY + diameter { continue }
            for x in stride(from: spacing, through: pageSize.width - radius, by: spacing) {
                if x < clipRect.minX - diameter || x > clipRect.maxX + diameter { continue }
                let dotRect = CGRect(
                    x: x - radius,
                    y: y - radius,
                    width: diameter,
                    height: diameter
                )
                context.fillEllipse(in: dotRect)
            }
        }
    }

    private static func drawCornell(
        in context: CGContext,
        pageSize: CGSize,
        color: PaperColor,
        spacing: CGFloat,
        lineOpacity: PaperLineOpacity,
        lineWidth: CGFloat
    ) {
        let sideMargin: CGFloat = 24
        let headerY: CGFloat = min(96, pageSize.height * 0.10)
        let summaryHeight: CGFloat = min(160, pageSize.height * 0.15)
        let summaryY: CGFloat = pageSize.height - summaryHeight
        let cueColumnX: CGFloat = pageSize.width * 0.28

        // Ruled lines in main notes section (right of cue column)
        context.setStrokeColor(color.scaledColor(color.lineUIColor, opacity: lineOpacity).cgColor)
        context.setLineWidth(lineWidth)
        context.beginPath()
        for y in stride(from: headerY + spacing, through: summaryY - 4, by: spacing) {
            context.move(to: CGPoint(x: cueColumnX + 10, y: y))
            context.addLine(to: CGPoint(x: pageSize.width - sideMargin, y: y))
        }

        // Ruled lines in bottom summary section all the way to the bottom edge
        for y in stride(from: summaryY + spacing, through: pageSize.height, by: spacing) {
            context.move(to: CGPoint(x: sideMargin, y: y))
            context.addLine(to: CGPoint(x: pageSize.width - sideMargin, y: y))
        }
        context.strokePath()

        // Structural Cornell dividers
        context.setStrokeColor(color.scaledColor(color.majorLineUIColor, opacity: lineOpacity).cgColor)
        context.setLineWidth(lineWidth * 1.5)
        context.beginPath()

        context.move(to: CGPoint(x: sideMargin, y: headerY))
        context.addLine(to: CGPoint(x: pageSize.width - sideMargin, y: headerY))

        context.move(to: CGPoint(x: sideMargin, y: summaryY))
        context.addLine(to: CGPoint(x: pageSize.width - sideMargin, y: summaryY))

        context.strokePath()

        // Cue column vertical accent line
        context.setStrokeColor(color.scaledColor(color.marginLineUIColor, opacity: lineOpacity).cgColor)
        context.setLineWidth(lineWidth * 1.5)
        context.beginPath()
        context.move(to: CGPoint(x: cueColumnX, y: headerY))
        context.addLine(to: CGPoint(x: cueColumnX, y: summaryY))
        context.strokePath()
    }
}
