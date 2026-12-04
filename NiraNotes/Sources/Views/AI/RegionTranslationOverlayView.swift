import SwiftUI

/// Interactive overlay allowing the user to drag a rectangular crop region with finger or Apple Pencil for instant translation.
struct RegionTranslationOverlayView: View {
    let targetLanguage: TranslationLanguage
    let onRegionSelected: (CGRect, CGSize) -> Void
    let onTranslateFullPage: () -> Void
    let onCancel: () -> Void

    @State private var dragStartPoint: CGPoint?
    @State private var dragCurrentPoint: CGPoint?

    private var selectionRect: CGRect? {
        guard let start = dragStartPoint, let current = dragCurrentPoint else { return nil }
        return CGRect(
            x: min(start.x, current.x),
            y: min(start.y, current.y),
            width: abs(current.x - start.x),
            height: abs(current.y - start.y)
        )
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                // Dimmed scrim with transparent cutout over selected area
                Canvas { context, size in
                    let fullRect = CGRect(origin: .zero, size: size)
                    context.fill(Path(fullRect), with: .color(Color.black.opacity(0.32)))
                    if let rect = selectionRect, rect.width > 2, rect.height > 2 {
                        context.blendMode = .destinationOut
                        context.fill(
                            Path(roundedRect: rect, cornerRadius: 6),
                            with: .color(.black)
                        )
                    }
                }
                .compositingGroup()
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 4, coordinateSpace: .local)
                        .onChanged { value in
                            if dragStartPoint == nil {
                                dragStartPoint = value.startLocation
                            }
                            dragCurrentPoint = value.location
                        }
                        .onEnded { value in
                            let start = dragStartPoint ?? value.startLocation
                            let end = value.location
                            let rect = CGRect(
                                x: min(start.x, end.x),
                                y: min(start.y, end.y),
                                width: abs(end.x - start.x),
                                height: abs(end.y - start.y)
                            )
                            dragStartPoint = nil
                            dragCurrentPoint = nil

                            if rect.width >= 20 && rect.height >= 20 {
                                onRegionSelected(rect, geometry.size)
                            }
                        }
                )

                // Selection border rectangle
                if let rect = selectionRect, rect.width > 2, rect.height > 2 {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, dash: [7, 4]))
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                        .allowsHitTesting(false)
                }

                // Floating guidance & quick action bar
                HStack(spacing: 10) {
                    Image(systemName: "crop")
                        .foregroundStyle(Color.accentColor)
                    Text("Çevrilecek alanı seçin (\(targetLanguage.displayName))")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)

                    Divider()
                        .frame(height: 16)

                    Button {
                        onTranslateFullPage()
                    } label: {
                        Text("Tüm Sayfayı Çevir")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)

                    Button {
                        onCancel()
                    } label: {
                        Text("İptal")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThickMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 4)
                .padding(.top, 14)
            }
        }
    }
}
