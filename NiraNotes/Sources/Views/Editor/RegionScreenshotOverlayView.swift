import SwiftUI

/// Interactive regional screenshot / snipping tool overlay for both Notebook and PDF editors.
/// Allows dragging a rectangular region with Apple Pencil or finger, fine-tuning all 4 corners
/// or moving the selection, and immediately copying to clipboard (`UIPasteboard.general.image`)
/// or sharing/saving via `UIActivityViewController`.
struct RegionScreenshotOverlayView: View {
    let onCopyRegion: (CGRect, CGSize) -> Void
    let onShareRegion: (CGRect, CGSize) -> Void
    let onCancel: () -> Void

    private enum Corner: CaseIterable {
        case topLeft
        case topRight
        case bottomRight
        case bottomLeft
    }

    private enum DragMode {
        case drawNew(origin: CGPoint)
        case move(initialRect: CGRect)
        case resize(corner: Corner, initialRect: CGRect)
    }

    @State private var selectionRect: CGRect?
    @State private var activeDragMode: DragMode?

    private let minSelectionSide: CGFloat = 28
    private let cornerHitRadius: CGFloat = 28

    var body: some View {
        GeometryReader { geometry in
            let viewportSize = geometry.size

            ZStack(alignment: .top) {
                // Dimmed scrim with transparent cutout over selected area
                Canvas { context, size in
                    let fullRect = CGRect(origin: .zero, size: size)
                    context.fill(Path(fullRect), with: .color(Color.black.opacity(0.36)))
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
                    DragGesture(minimumDistance: 2, coordinateSpace: .local)
                        .onChanged { value in
                            handleDragChanged(value, in: viewportSize)
                        }
                        .onEnded { _ in
                            handleDragEnded()
                        }
                )

                // Selection border + 4 fine-tuning corner handles
                if let rect = selectionRect, rect.width > 2, rect.height > 2 {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.95), lineWidth: 2.2)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.4, dash: [6, 4]))
                        )
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                        .allowsHitTesting(false)

                    // 4 Corner resize handles
                    ForEach(Corner.allCases, id: \.self) { corner in
                        let pt = cornerPoint(corner, in: rect)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 18, height: 18)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.accentColor, lineWidth: 2.2)
                            )
                            .shadow(color: .black.opacity(0.28), radius: 3, x: 0, y: 1)
                            .position(pt)
                            .allowsHitTesting(false)
                    }

                    // Floating quick action bar once the user releases the drag
                    if activeDragMode == nil && rect.width >= minSelectionSide && rect.height >= minSelectionSide {
                        floatingActionBar(for: rect, in: viewportSize)
                            .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }
                }

                // Top guidance banner when no selection is drawn yet
                if selectionRect == nil {
                    HStack(spacing: 10) {
                        Image(systemName: "crop")
                            .foregroundStyle(Color.accentColor)
                        Text("Ekran görüntüsü için alan çizin (kalem veya parmakla)")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)

                        Divider()
                            .frame(height: 16)

                        Button("İptal") {
                            onCancel()
                        }
                        .font(.caption.weight(.semibold))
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

    // MARK: - Floating Action Bar (Below / Above Selection)

    @ViewBuilder
    private func floatingActionBar(for rect: CGRect, in viewportSize: CGSize) -> some View {
        let barHeight: CGFloat = 42
        let barEstimatedWidth: CGFloat = 310
        let placeBelow = (rect.maxY + 14 + barHeight) <= (viewportSize.height - 16)
        let rawY = placeBelow ? (rect.maxY + 14 + barHeight * 0.5) : max(rect.minY - 14 - barHeight * 0.5, barHeight * 0.5 + 12)
        let minX = min(barEstimatedWidth * 0.5 + 12, viewportSize.width * 0.5)
        let maxX = max(viewportSize.width - barEstimatedWidth * 0.5 - 12, minX)
        let barX = min(max(rect.midX, minX), maxX)

        HStack(spacing: 8) {
            Button {
                onCopyRegion(rect, viewportSize)
            } label: {
                Label("Kopyala", systemImage: "doc.on.doc.fill")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button {
                onShareRegion(rect, viewportSize)
            } label: {
                Label("Kaydet / Paylaş", systemImage: "square.and.arrow.up")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                onCancel()
            } label: {
                Text("İptal")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThickMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.22), radius: 12, x: 0, y: 4)
        .position(x: barX, y: rawY)
    }

    // MARK: - Drag State Machine

    private func handleDragChanged(_ value: DragGesture.Value, in viewportSize: CGSize) {
        if activeDragMode == nil {
            let start = clampPoint(value.startLocation, in: viewportSize)
            if let existing = selectionRect {
                if let hitCorner = nearestCorner(to: start, in: existing) {
                    activeDragMode = .resize(corner: hitCorner, initialRect: existing)
                } else if existing.contains(start) {
                    activeDragMode = .move(initialRect: existing)
                } else {
                    activeDragMode = .drawNew(origin: start)
                }
            } else {
                activeDragMode = .drawNew(origin: start)
            }
        }

        guard let mode = activeDragMode else { return }
        let current = clampPoint(value.location, in: viewportSize)

        switch mode {
        case .drawNew(let origin):
            selectionRect = CGRect(
                x: min(origin.x, current.x),
                y: min(origin.y, current.y),
                width: abs(current.x - origin.x),
                height: abs(current.y - origin.y)
            )

        case .move(let initialRect):
            let dx = value.translation.width
            let dy = value.translation.height
            let maxX = max(viewportSize.width - initialRect.width, 0)
            let maxY = max(viewportSize.height - initialRect.height, 0)
            let newX = min(max(initialRect.minX + dx, 0), maxX)
            let newY = min(max(initialRect.minY + dy, 0), maxY)
            selectionRect = CGRect(x: newX, y: newY, width: initialRect.width, height: initialRect.height)

        case .resize(let corner, let initialRect):
            var minX = initialRect.minX
            var maxX = initialRect.maxX
            var minY = initialRect.minY
            var maxY = initialRect.maxY

            switch corner {
            case .topLeft:
                minX = min(current.x, maxX - minSelectionSide)
                minY = min(current.y, maxY - minSelectionSide)
            case .topRight:
                maxX = max(current.x, minX + minSelectionSide)
                minY = min(current.y, maxY - minSelectionSide)
            case .bottomRight:
                maxX = max(current.x, minX + minSelectionSide)
                maxY = max(current.y, minY + minSelectionSide)
            case .bottomLeft:
                minX = min(current.x, maxX - minSelectionSide)
                maxY = max(current.y, minY + minSelectionSide)
            }

            minX = max(0, minX)
            minY = max(0, minY)
            maxX = min(viewportSize.width, maxX)
            maxY = min(viewportSize.height, maxY)
            selectionRect = CGRect(
                x: minX,
                y: minY,
                width: max(maxX - minX, minSelectionSide),
                height: max(maxY - minY, minSelectionSide)
            )
        }
    }

    private func handleDragEnded() {
        defer { activeDragMode = nil }
        if let rect = selectionRect,
           rect.width < minSelectionSide || rect.height < minSelectionSide {
            selectionRect = nil
        }
    }

    // MARK: - Geometry Helpers

    private func cornerPoint(_ corner: Corner, in rect: CGRect) -> CGPoint {
        switch corner {
        case .topLeft: return CGPoint(x: rect.minX, y: rect.minY)
        case .topRight: return CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        case .bottomLeft: return CGPoint(x: rect.minX, y: rect.maxY)
        }
    }

    private func nearestCorner(to point: CGPoint, in rect: CGRect) -> Corner? {
        var bestCorner: Corner?
        var bestDistance = cornerHitRadius
        for corner in Corner.allCases {
            let pt = cornerPoint(corner, in: rect)
            let dist = hypot(point.x - pt.x, point.y - pt.y)
            if dist <= bestDistance {
                bestDistance = dist
                bestCorner = corner
            }
        }
        return bestCorner
    }

    private func clampPoint(_ pt: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(
            x: min(max(pt.x, 0), max(size.width, 1)),
            y: min(max(pt.y, 0), max(size.height, 1))
        )
    }
}

struct SharedImageItem: Identifiable {
    let id = UUID()
    let image: UIImage
}
