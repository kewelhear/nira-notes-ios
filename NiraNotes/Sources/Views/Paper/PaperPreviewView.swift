import SwiftUI

struct PaperPreviewView: View {
    let paperColor: PaperColor
    let paperTemplate: PaperTemplate
    let orientation: PageOrientation
    var cornerRadius: CGFloat = 10

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cgContext in
                PaperTemplateRenderer.draw(
                    in: cgContext,
                    rect: CGRect(origin: .zero, size: size),
                    pageSize: orientation.pageSize,
                    color: paperColor,
                    template: paperTemplate
                )
            }
        }
        .aspectRatio(orientation.aspectRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(paperColor.borderSwiftUIColor, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.08), radius: 5, x: 0, y: 2)
    }
}
