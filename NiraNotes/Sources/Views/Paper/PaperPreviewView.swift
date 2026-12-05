import SwiftUI

struct PaperPreviewView: View {
    let paperColor: PaperColor
    let paperTemplate: PaperTemplate
    let pageSizePreset: PageSizePreset
    let orientation: PageOrientation
    let templateSpacing: CGFloat
    let lineOpacity: PaperLineOpacity
    var cornerRadius: CGFloat = 10

    init(
        paperColor: PaperColor,
        paperTemplate: PaperTemplate,
        pageSizePreset: PageSizePreset = .a4,
        orientation: PageOrientation,
        templateSpacing: CGFloat = PaperTemplateStyle.defaultSpacing,
        lineOpacity: PaperLineOpacity = .medium,
        cornerRadius: CGFloat = 10
    ) {
        self.paperColor = paperColor
        self.paperTemplate = paperTemplate
        self.pageSizePreset = pageSizePreset
        self.orientation = orientation
        self.templateSpacing = templateSpacing
        self.lineOpacity = lineOpacity
        self.cornerRadius = cornerRadius
    }

    init(style: PaperTemplateStyle, cornerRadius: CGFloat = 10) {
        self.paperColor = style.paperColor
        self.paperTemplate = style.paperTemplate
        self.pageSizePreset = style.pageSizePreset
        self.orientation = style.pageOrientation
        self.templateSpacing = style.clampedSpacing
        self.lineOpacity = style.lineOpacity
        self.cornerRadius = cornerRadius
    }

    private var pageSize: CGSize {
        pageSizePreset.size(for: orientation)
    }

    private var aspectRatio: CGFloat {
        pageSize.width / max(pageSize.height, 1)
    }

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cgContext in
                PaperTemplateRenderer.draw(
                    in: cgContext,
                    rect: CGRect(origin: .zero, size: size),
                    pageSize: pageSize,
                    color: paperColor,
                    template: paperTemplate,
                    spacing: templateSpacing,
                    lineOpacity: lineOpacity
                )
            }
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(paperColor.borderSwiftUIColor, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.08), radius: 5, x: 0, y: 2)
    }
}
