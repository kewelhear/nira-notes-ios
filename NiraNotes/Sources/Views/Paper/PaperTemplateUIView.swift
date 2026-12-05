import UIKit

final class PaperTemplateUIView: UIView {
    var paperColor: PaperColor = .white {
        didSet {
            if oldValue != paperColor {
                setNeedsDisplay()
            }
        }
    }

    var paperTemplate: PaperTemplate = .lined {
        didSet {
            if oldValue != paperTemplate {
                setNeedsDisplay()
            }
        }
    }

    var pageSize: CGSize = PageSizePreset.a4.size(for: .portrait) {
        didSet {
            if oldValue != pageSize {
                setNeedsDisplay()
            }
        }
    }

    var templateSpacing: CGFloat = PaperTemplateStyle.defaultSpacing {
        didSet {
            if abs(oldValue - templateSpacing) > 0.1 {
                setNeedsDisplay()
            }
        }
    }

    var lineOpacity: PaperLineOpacity = .medium {
        didSet {
            if oldValue != lineOpacity {
                setNeedsDisplay()
            }
        }
    }

    func apply(style: PaperTemplateStyle) {
        let changed = paperColor != style.paperColor
            || paperTemplate != style.paperTemplate
            || pageSize != style.pageSize
            || abs(templateSpacing - style.clampedSpacing) > 0.1
            || lineOpacity != style.lineOpacity
        paperColor = style.paperColor
        paperTemplate = style.paperTemplate
        pageSize = style.pageSize
        templateSpacing = style.clampedSpacing
        lineOpacity = style.lineOpacity
        if changed {
            setNeedsDisplay()
        }
    }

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
        contentMode = .redraw
        backgroundColor = .clear
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 3)
        layer.masksToBounds = false
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(rect: bounds).cgPath
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        PaperTemplateRenderer.draw(
            in: context,
            rect: bounds,
            pageSize: pageSize,
            color: paperColor,
            template: paperTemplate,
            spacing: templateSpacing,
            lineOpacity: lineOpacity
        )
    }
}
