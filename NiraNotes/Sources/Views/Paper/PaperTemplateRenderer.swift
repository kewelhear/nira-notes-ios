import CoreGraphics
import UIKit

enum PaperTemplateRenderer {
    /// Renders paper background color and crisp vector stationery template scaled cleanly to `rect`.
    static func draw(
        in context: CGContext,
        rect: CGRect,
        pageSize: CGSize,
        color: PaperColor,
        template: PaperTemplate
    ) {
        guard rect.width > 0, rect.height > 0, pageSize.width > 0, pageSize.height > 0 else {
            return
        }

        context.saveGState()

        // Fill base paper color
        context.setFillColor(color.uiColor.cgColor)
        context.fill(rect)

        let scaleX = rect.width / pageSize.width
        let scaleY = rect.height / pageSize.height
        let scale = min(scaleX, scaleY)

        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: scaleX, y: scaleY)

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
                color: color,
                lineWidth: baseStrokeWidth
            )

        case .grid:
            drawGrid(
                in: context,
                pageSize: pageSize,
                color: color,
                spacing: 28,
                lineWidth: baseStrokeWidth
            )

        case .millimeter:
            drawMillimeter(
                in: context,
                pageSize: pageSize,
                color: color,
                hairlineWidth: hairlineWidth,
                baseStrokeWidth: baseStrokeWidth
            )

        case .dotted:
            drawDotted(
                in: context,
                pageSize: pageSize,
                color: color,
                spacing: 26,
                scale: scale
            )

        case .cornell:
            drawCornell(
                in: context,
                pageSize: pageSize,
                color: color,
                lineWidth: baseStrokeWidth
            )
        }

        context.restoreGState()
    }

    // MARK: - Templates

    private static func drawLined(
        in context: CGContext,
        pageSize: CGSize,
        color: PaperColor,
        lineWidth: CGFloat
    ) {
        let topMargin: CGFloat = 88
        let bottomMargin: CGFloat = 52
        let spacing: CGFloat = 32
        let leftMarginX: CGFloat = 78

        // Horizontal ruled lines
        context.setStrokeColor(color.lineUIColor.cgColor)
        context.setLineWidth(lineWidth)
        context.beginPath()

        var y = topMargin
        while y <= pageSize.height - bottomMargin {
            context.move(to: CGPoint(x: 0, y: y))
            context.addLine(to: CGPoint(x: pageSize.width, y: y))
            y += spacing
        }
        context.strokePath()

        // Vertical margin line
        context.setStrokeColor(color.marginLineUIColor.cgColor)
        context.setLineWidth(lineWidth * 1.15)
        context.beginPath()
        context.move(to: CGPoint(x: leftMarginX, y: 0))
        context.addLine(to: CGPoint(x: leftMarginX, y: pageSize.height))
        context.strokePath()
    }

    private static func drawGrid(
        in context: CGContext,
        pageSize: CGSize,
        color: PaperColor,
        spacing: CGFloat,
        lineWidth: CGFloat
    ) {
        let inset: CGFloat = 24
        context.setStrokeColor(color.lineUIColor.cgColor)
        context.setLineWidth(lineWidth)
        context.beginPath()

        var x = inset
        while x <= pageSize.width - inset {
            context.move(to: CGPoint(x: x, y: inset))
            context.addLine(to: CGPoint(x: x, y: pageSize.height - inset))
            x += spacing
        }

        var y = inset
        while y <= pageSize.height - inset {
            context.move(to: CGPoint(x: inset, y: y))
            context.addLine(to: CGPoint(x: pageSize.width - inset, y: y))
            y += spacing
        }

        context.strokePath()
    }

    private static func drawMillimeter(
        in context: CGContext,
        pageSize: CGSize,
        color: PaperColor,
        hairlineWidth: CGFloat,
        baseStrokeWidth: CGFloat
    ) {
        let inset: CGFloat = 24
        let minorStep: CGFloat = 8
        let maxX = pageSize.width - inset
        let maxY = pageSize.height - inset

        // Minor 1mm grid
        context.setStrokeColor(color.lineUIColor.withAlphaComponent(0.32).cgColor)
        context.setLineWidth(hairlineWidth)
        context.beginPath()
        var stepIndex = 0
        var x = inset
        while x <= maxX + 0.01 {
            if stepIndex % 5 != 0 {
                context.move(to: CGPoint(x: x, y: inset))
                context.addLine(to: CGPoint(x: x, y: maxY))
            }
            x += minorStep
            stepIndex += 1
        }
        stepIndex = 0
        var y = inset
        while y <= maxY + 0.01 {
            if stepIndex % 5 != 0 {
                context.move(to: CGPoint(x: inset, y: y))
                context.addLine(to: CGPoint(x: maxX, y: y))
            }
            y += minorStep
            stepIndex += 1
        }
        context.strokePath()

        // Medium 5mm grid
        context.setStrokeColor(color.lineUIColor.withAlphaComponent(0.65).cgColor)
        context.setLineWidth(baseStrokeWidth * 0.85)
        context.beginPath()
        stepIndex = 0
        x = inset
        while x <= maxX + 0.01 {
            if stepIndex % 5 == 0 && stepIndex % 10 != 0 {
                context.move(to: CGPoint(x: x, y: inset))
                context.addLine(to: CGPoint(x: x, y: maxY))
            }
            x += minorStep
            stepIndex += 1
        }
        stepIndex = 0
        y = inset
        while y <= maxY + 0.01 {
            if stepIndex % 5 == 0 && stepIndex % 10 != 0 {
                context.move(to: CGPoint(x: inset, y: y))
                context.addLine(to: CGPoint(x: maxX, y: y))
            }
            y += minorStep
            stepIndex += 1
        }
        context.strokePath()

        // Major 10mm engineering grid
        context.setStrokeColor(color.majorLineUIColor.cgColor)
        context.setLineWidth(baseStrokeWidth * 1.25)
        context.beginPath()
        stepIndex = 0
        x = inset
        while x <= maxX + 0.01 {
            if stepIndex % 10 == 0 {
                context.move(to: CGPoint(x: x, y: inset))
                context.addLine(to: CGPoint(x: x, y: maxY))
            }
            x += minorStep
            stepIndex += 1
        }
        stepIndex = 0
        y = inset
        while y <= maxY + 0.01 {
            if stepIndex % 10 == 0 {
                context.move(to: CGPoint(x: inset, y: y))
                context.addLine(to: CGPoint(x: maxX, y: y))
            }
            y += minorStep
            stepIndex += 1
        }
        context.strokePath()
    }

    private static func drawDotted(
        in context: CGContext,
        pageSize: CGSize,
        color: PaperColor,
        spacing: CGFloat,
        scale: CGFloat
    ) {
        let inset: CGFloat = 32
        let radius = max(1.4, 1.35 / max(scale, 0.25))

        context.setFillColor(color.majorLineUIColor.cgColor)
        var y = inset
        while y <= pageSize.height - inset {
            var x = inset
            while x <= pageSize.width - inset {
                let dotRect = CGRect(
                    x: x - radius,
                    y: y - radius,
                    width: radius * 2,
                    height: radius * 2
                )
                context.fillEllipse(in: dotRect)
                x += spacing
            }
            y += spacing
        }
    }

    private static func drawCornell(
        in context: CGContext,
        pageSize: CGSize,
        color: PaperColor,
        lineWidth: CGFloat
    ) {
        let margin: CGFloat = 36
        let headerY: CGFloat = 96
        let summaryY: CGFloat = pageSize.height - 156
        let cueColumnX: CGFloat = pageSize.width * 0.29
        let noteSpacing: CGFloat = 30

        // Ruled lines in main notes section (right of cue column)
        context.setStrokeColor(color.lineUIColor.cgColor)
        context.setLineWidth(lineWidth)
        context.beginPath()
        var y = headerY + noteSpacing
        while y < summaryY - 8 {
            context.move(to: CGPoint(x: cueColumnX + 12, y: y))
            context.addLine(to: CGPoint(x: pageSize.width - margin, y: y))
            y += noteSpacing
        }

        // Ruled lines in bottom summary section
        y = summaryY + noteSpacing
        while y <= pageSize.height - margin {
            context.move(to: CGPoint(x: margin, y: y))
            context.addLine(to: CGPoint(x: pageSize.width - margin, y: y))
            y += noteSpacing
        }
        context.strokePath()

        // Structural Cornell dividers
        context.setStrokeColor(color.majorLineUIColor.cgColor)
        context.setLineWidth(lineWidth * 1.5)
        context.beginPath()

        // Header divider
        context.move(to: CGPoint(x: margin, y: headerY))
        context.addLine(to: CGPoint(x: pageSize.width - margin, y: headerY))

        // Summary divider
        context.move(to: CGPoint(x: margin, y: summaryY))
        context.addLine(to: CGPoint(x: pageSize.width - margin, y: summaryY))

        context.strokePath()

        // Cue column vertical accent line
        context.setStrokeColor(color.marginLineUIColor.cgColor)
        context.setLineWidth(lineWidth * 1.5)
        context.beginPath()
        context.move(to: CGPoint(x: cueColumnX, y: headerY))
        context.addLine(to: CGPoint(x: cueColumnX, y: summaryY))
        context.strokePath()
    }
}
