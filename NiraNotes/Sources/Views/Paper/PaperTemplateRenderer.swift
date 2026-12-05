import CoreGraphics
import UIKit

enum PaperTemplateRenderer {
    /// Renders paper background color and crisp vector stationery template scaled cleanly to `rect`,
    /// honoring customizable line/grid/dot spacing (`12...60 pt`) and line visibility opacity.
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
                spacing: clampedSpacing,
                lineOpacity: lineOpacity,
                lineWidth: baseStrokeWidth
            )

        case .grid:
            drawGrid(
                in: context,
                pageSize: pageSize,
                color: color,
                spacing: clampedSpacing,
                lineOpacity: lineOpacity,
                lineWidth: baseStrokeWidth
            )

        case .millimeter:
            drawMillimeter(
                in: context,
                pageSize: pageSize,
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

    // MARK: - Templates

    private static func drawLined(
        in context: CGContext,
        pageSize: CGSize,
        color: PaperColor,
        spacing: CGFloat,
        lineOpacity: PaperLineOpacity,
        lineWidth: CGFloat
    ) {
        let topMargin: CGFloat = min(84, pageSize.height * 0.085)
        let bottomMargin: CGFloat = min(48, pageSize.height * 0.05)
        let leftMarginX: CGFloat = min(78, pageSize.width * 0.10)

        // Horizontal ruled lines
        context.setStrokeColor(color.scaledColor(color.lineUIColor, opacity: lineOpacity).cgColor)
        context.setLineWidth(lineWidth)
        context.beginPath()

        var y = topMargin
        while y <= pageSize.height - bottomMargin + 0.01 {
            context.move(to: CGPoint(x: 0, y: y))
            context.addLine(to: CGPoint(x: pageSize.width, y: y))
            y += spacing
        }
        context.strokePath()

        // Vertical margin line
        context.setStrokeColor(color.scaledColor(color.marginLineUIColor, opacity: lineOpacity).cgColor)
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
        lineOpacity: PaperLineOpacity,
        lineWidth: CGFloat
    ) {
        let inset: CGFloat = 24
        let maxX = pageSize.width - inset
        let maxY = pageSize.height - inset

        context.setStrokeColor(color.scaledColor(color.lineUIColor, opacity: lineOpacity).cgColor)
        context.setLineWidth(lineWidth)
        context.beginPath()

        var x = inset
        while x <= maxX + 0.01 {
            context.move(to: CGPoint(x: x, y: inset))
            context.addLine(to: CGPoint(x: x, y: maxY))
            x += spacing
        }

        var y = inset
        while y <= maxY + 0.01 {
            context.move(to: CGPoint(x: inset, y: y))
            context.addLine(to: CGPoint(x: maxX, y: y))
            y += spacing
        }

        context.strokePath()
    }

    private static func drawMillimeter(
        in context: CGContext,
        pageSize: CGSize,
        color: PaperColor,
        majorSpacing: CGFloat,
        lineOpacity: PaperLineOpacity,
        hairlineWidth: CGFloat,
        baseStrokeWidth: CGFloat
    ) {
        let inset: CGFloat = 24
        let maxX = pageSize.width - inset
        let maxY = pageSize.height - inset

        // Each major engineering block (e.g. 10mm) is divided into 5 subdivisions;
        // draw fine subdivisions cleanly while scaling smoothly with the user's spacing slider.
        let subdivisions = 5
        let minorStep = max(majorSpacing / CGFloat(subdivisions), 2.4)

        // Fine subdivision grid
        context.setStrokeColor(
            color.scaledColor(color.lineUIColor.withAlphaComponent(0.35), opacity: lineOpacity).cgColor
        )
        context.setLineWidth(hairlineWidth)
        context.beginPath()
        var stepIndex = 0
        var x = inset
        while x <= maxX + 0.01 {
            if stepIndex % subdivisions != 0 {
                context.move(to: CGPoint(x: x, y: inset))
                context.addLine(to: CGPoint(x: x, y: maxY))
            }
            x += minorStep
            stepIndex += 1
        }
        stepIndex = 0
        var y = inset
        while y <= maxY + 0.01 {
            if stepIndex % subdivisions != 0 {
                context.move(to: CGPoint(x: inset, y: y))
                context.addLine(to: CGPoint(x: maxX, y: y))
            }
            y += minorStep
            stepIndex += 1
        }
        context.strokePath()

        // Medium 1-block grid
        context.setStrokeColor(
            color.scaledColor(color.lineUIColor.withAlphaComponent(0.75), opacity: lineOpacity).cgColor
        )
        context.setLineWidth(baseStrokeWidth * 0.9)
        context.beginPath()
        stepIndex = 0
        x = inset
        while x <= maxX + 0.01 {
            if stepIndex % subdivisions == 0 && stepIndex % (subdivisions * 2) != 0 {
                context.move(to: CGPoint(x: x, y: inset))
                context.addLine(to: CGPoint(x: x, y: maxY))
            }
            x += minorStep
            stepIndex += 1
        }
        stepIndex = 0
        y = inset
        while y <= maxY + 0.01 {
            if stepIndex % subdivisions == 0 && stepIndex % (subdivisions * 2) != 0 {
                context.move(to: CGPoint(x: inset, y: y))
                context.addLine(to: CGPoint(x: maxX, y: y))
            }
            y += minorStep
            stepIndex += 1
        }
        context.strokePath()

        // Major 2-block engineering accent grid
        context.setStrokeColor(color.scaledColor(color.majorLineUIColor, opacity: lineOpacity).cgColor)
        context.setLineWidth(baseStrokeWidth * 1.25)
        context.beginPath()
        stepIndex = 0
        x = inset
        while x <= maxX + 0.01 {
            if stepIndex % (subdivisions * 2) == 0 {
                context.move(to: CGPoint(x: x, y: inset))
                context.addLine(to: CGPoint(x: x, y: maxY))
            }
            x += minorStep
            stepIndex += 1
        }
        stepIndex = 0
        y = inset
        while y <= maxY + 0.01 {
            if stepIndex % (subdivisions * 2) == 0 {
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
        lineOpacity: PaperLineOpacity,
        scale: CGFloat
    ) {
        let inset: CGFloat = 28
        let radius = max(1.35, 1.35 / max(scale, 0.25))

        context.setFillColor(color.scaledColor(color.majorLineUIColor, opacity: lineOpacity).cgColor)
        var y = inset
        while y <= pageSize.height - inset + 0.01 {
            var x = inset
            while x <= pageSize.width - inset + 0.01 {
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
        spacing: CGFloat,
        lineOpacity: PaperLineOpacity,
        lineWidth: CGFloat
    ) {
        let margin: CGFloat = 36
        let headerY: CGFloat = min(96, pageSize.height * 0.11)
        let summaryHeight: CGFloat = min(156, pageSize.height * 0.16)
        let summaryY: CGFloat = pageSize.height - summaryHeight
        let cueColumnX: CGFloat = pageSize.width * 0.29

        // Ruled lines in main notes section (right of cue column)
        context.setStrokeColor(color.scaledColor(color.lineUIColor, opacity: lineOpacity).cgColor)
        context.setLineWidth(lineWidth)
        context.beginPath()
        var y = headerY + spacing
        while y < summaryY - 6 {
            context.move(to: CGPoint(x: cueColumnX + 12, y: y))
            context.addLine(to: CGPoint(x: pageSize.width - margin, y: y))
            y += spacing
        }

        // Ruled lines in bottom summary section
        y = summaryY + spacing
        while y <= pageSize.height - margin + 0.01 {
            context.move(to: CGPoint(x: margin, y: y))
            context.addLine(to: CGPoint(x: pageSize.width - margin, y: y))
            y += spacing
        }
        context.strokePath()

        // Structural Cornell dividers
        context.setStrokeColor(color.scaledColor(color.majorLineUIColor, opacity: lineOpacity).cgColor)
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
        context.setStrokeColor(color.scaledColor(color.marginLineUIColor, opacity: lineOpacity).cgColor)
        context.setLineWidth(lineWidth * 1.5)
        context.beginPath()
        context.move(to: CGPoint(x: cueColumnX, y: headerY))
        context.addLine(to: CGPoint(x: cueColumnX, y: summaryY))
        context.strokePath()
    }
}
