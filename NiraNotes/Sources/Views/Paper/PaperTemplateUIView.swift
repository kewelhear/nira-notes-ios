import UIKit

/// Vector-tiled stationery background (`CATiledLayer`) that renders lines, squares, dots,
/// millimeter engineering grids, and Cornell dividers edge-to-edge across the full page bounds
/// on any size (A4, A3, A5, B5, US Letter, 16:9, Portrait & Landscape) at any zoom scale (0.3x–4.0x)
/// without hitting single-bitmap GPU texture limits or clipping mid-page.
final class PaperTemplateUIView: UIView {
    override class var layerClass: AnyClass {
        CATiledLayer.self
    }

    private let stateLock = NSLock()
    private var renderStyle: PaperTemplateStyle = PaperTemplateStyle()
    private var renderBoundsSize: CGSize = PageSizePreset.a4.size(for: .portrait)
    private var lastAppliedBoundsSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        isUserInteractionEnabled = false
        isOpaque = true
        clipsToBounds = true
        backgroundColor = renderStyle.paperColor.uiColor

        if let tiledLayer = layer as? CATiledLayer {
            tiledLayer.levelsOfDetail = 4
            tiledLayer.levelsOfDetailBias = 4
            tiledLayer.tileSize = CGSize(width: 512, height: 512)
        }
    }

    func apply(style: PaperTemplateStyle) {
        stateLock.lock()
        let changed = (renderStyle != style)
        renderStyle = style
        if renderBoundsSize.width <= 1 || renderBoundsSize.height <= 1 {
            renderBoundsSize = style.pageSize
        }
        stateLock.unlock()

        backgroundColor = style.paperColor.uiColor
        if changed {
            layer.contents = nil
            layer.setNeedsDisplay()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 1, bounds.height > 1 else { return }
        if abs(lastAppliedBoundsSize.width - bounds.width) > 0.5
            || abs(lastAppliedBoundsSize.height - bounds.height) > 0.5 {
            lastAppliedBoundsSize = bounds.size
            stateLock.lock()
            renderBoundsSize = bounds.size
            stateLock.unlock()
            layer.contents = nil
            layer.setNeedsDisplay()
        }
    }

    // Empty override ensures CoreAnimation invokes `draw(_:in:)` on CATiledLayer
    override func draw(_ rect: CGRect) {}

    override func draw(_ layer: CALayer, in ctx: CGContext) {
        stateLock.lock()
        let style = renderStyle
        let boundsSize = (renderBoundsSize.width > 1 && renderBoundsSize.height > 1)
            ? renderBoundsSize
            : style.pageSize
        stateLock.unlock()

        let pageRect = CGRect(origin: .zero, size: boundsSize)
        PaperTemplateRenderer.draw(
            in: ctx,
            rect: pageRect,
            pageSize: boundsSize,
            color: style.paperColor,
            template: style.paperTemplate,
            spacing: style.clampedSpacing,
            lineOpacity: style.lineOpacity
        )
    }
}
