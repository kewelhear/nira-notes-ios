import SwiftUI
import UIKit

/// Icon-first embedded horizontal scrollable custom pen and drawing toolbar (no text labels on tools).
/// Selected tools lift subtly and glow in the app's accent color; long-pressing or hovering reveals the tool name.
struct CustomDrawingToolbarView: View {
    @Bindable var manager: WorkspaceToolPickerManager

    @State private var showEraserPopover: Bool = false
    @State private var showHighlighterPopover: Bool = false
    @State private var showWidthPopover: Bool = false
    @State private var tooltipTool: DrawingToolKind?

    private var activeColorBinding: Binding<Color> {
        Binding(
            get: { manager.currentSwiftUIColor },
            set: { manager.setCurrentColor($0) }
        )
    }

    private var activeWidthBinding: Binding<CGFloat> {
        Binding(
            get: { manager.currentWidth },
            set: { manager.setCurrentWidth($0) }
        )
    }

    private var activePalette: [PenColorPreset] {
        manager.selectedTool == .highlighter
            ? PenColorPreset.highlighterPalette
            : PenColorPreset.standardPenPalette
    }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    // MARK: - Icon-Only Drawing Tools (12 Tools)
                    HStack(spacing: 6) {
                        ForEach(DrawingToolKind.allCases) { tool in
                            toolIconButton(for: tool)
                        }
                    }
                    .padding(.vertical, 4)

                    // MARK: - Thickness Presets + Fine Slider
                    if manager.selectedTool != .lasso {
                        toolbarDivider

                        HStack(spacing: 6) {
                            ForEach(manager.selectedTool.widthPresets, id: \.self) { preset in
                                thicknessPresetButton(preset)
                            }

                            Button {
                                showWidthPopover = true
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "slider.horizontal.3")
                                        .font(.caption)
                                    Text(String(format: "%.1f", manager.currentWidth))
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule()
                                        .fill(Color(uiColor: .secondarySystemFill))
                                )
                                .foregroundStyle(Color.primary)
                            }
                            .buttonStyle(.plain)
                            .popover(isPresented: $showWidthPopover, arrowEdge: .top) {
                                widthSliderPopover
                            }
                            .help("İnce kalınlık ayarı")
                        }
                    }

                    // MARK: - Color Palette + Custom ColorPicker
                    if manager.selectedTool.isInkingTool {
                        toolbarDivider

                        HStack(spacing: 7) {
                            ForEach(activePalette) { preset in
                                colorSwatchButton(preset)
                            }

                            ColorPicker("", selection: activeColorBinding, supportsOpacity: false)
                                .labelsHidden()
                                .frame(width: 28, height: 28)
                                .accessibilityLabel("Özel Renk Seç")
                        }
                    }

                    toolbarDivider

                    // MARK: - Insert Media (Photos / Files / Document Scanner)
                    Menu {
                        Button {
                            manager.requestInsertMedia(.photos)
                        } label: {
                            Label("Fotoğraflardan Seç", systemImage: "photo.on.rectangle")
                        }

                        Button {
                            manager.requestInsertMedia(.files)
                        } label: {
                            Label("Dosyalardan Seç", systemImage: "folder")
                        }

                        Button {
                            manager.requestInsertMedia(.documentScanner)
                        } label: {
                            Label("Belge Tara (Kamera)", systemImage: "doc.viewfinder")
                        }
                    } label: {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 36, height: 36)
                            .background(
                                Circle()
                                    .fill(Color.accentColor.opacity(0.14))
                            )
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .help("Görsel Ekle veya Belge Tara")

                    toolbarDivider

                    // MARK: - Undo / Redo
                    HStack(spacing: 4) {
                        Button {
                            manager.undoActivePane()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.subheadline.weight(.medium))
                                .frame(width: 34, height: 34)
                                .background(
                                    Circle()
                                        .fill(Color(uiColor: .secondarySystemFill))
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!manager.canUndoActivePane)
                        .opacity(manager.canUndoActivePane ? 1.0 : 0.4)
                        .help("Geri Al")

                        Button {
                            manager.redoActivePane()
                        } label: {
                            Image(systemName: "arrow.uturn.forward")
                                .font(.subheadline.weight(.medium))
                                .frame(width: 34, height: 34)
                                .background(
                                    Circle()
                                        .fill(Color(uiColor: .secondarySystemFill))
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!manager.canRedoActivePane)
                        .opacity(manager.canRedoActivePane ? 1.0 : 0.4)
                        .help("Yinele")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }
            .background(.bar)
            .overlay(alignment: .bottom) {
                Divider()
            }

            // Floating long-press tool name hint pill
            if let tip = tooltipTool {
                Text(tip.displayName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.black.opacity(0.78)))
                    .padding(.top, 2)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Icon-Only Tool Button

    @ViewBuilder
    private func toolIconButton(for tool: DrawingToolKind) -> some View {
        let isSelected = manager.selectedTool == tool
        let inkColor = manager.color(for: tool)

        Button {
            if tool == .eraser && isSelected {
                showEraserPopover = true
            } else if tool == .highlighter && isSelected {
                showHighlighterPopover = true
            } else {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                    manager.selectedTool = tool
                }
            }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.accentColor.opacity(0.18)
                            : Color(uiColor: .secondarySystemFill).opacity(0.75)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                isSelected ? Color.accentColor : Color.clear,
                                lineWidth: isSelected ? 1.8 : 0
                            )
                    )
                    .shadow(
                        color: isSelected ? Color.accentColor.opacity(0.32) : Color.clear,
                        radius: isSelected ? 6 : 0,
                        x: 0,
                        y: isSelected ? 3 : 0
                    )

                ToolNibIconView(
                    tool: tool,
                    inkColor: inkColor,
                    isSelected: isSelected,
                    isHighlighterStraightLocked: manager.highlighterStraightLineLock
                )
            }
            .frame(width: 40, height: 38)
            .offset(y: isSelected ? -3.5 : 0)
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isSelected)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.4)
                .onEnded { _ in
                    withAnimation(.easeInOut(duration: 0.15)) {
                        tooltipTool = tool
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        if tooltipTool == tool {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                tooltipTool = nil
                            }
                        }
                    }
                }
        )
        .accessibilityLabel(tool.displayName)
        .help(tool.displayName)
        .popover(
            isPresented: Binding(
                get: { tool == .eraser && showEraserPopover },
                set: { if !$0 { showEraserPopover = false } }
            ),
            arrowEdge: .top
        ) {
            eraserSettingsPopover
        }
        .popover(
            isPresented: Binding(
                get: { tool == .highlighter && showHighlighterPopover },
                set: { if !$0 { showHighlighterPopover = false } }
            ),
            arrowEdge: .top
        ) {
            highlighterSettingsPopover
        }
    }

    // MARK: - Thickness Preset Button

    private func thicknessPresetButton(_ width: CGFloat) -> some View {
        let isSelected = abs(manager.currentWidth - width) < 0.35
        let range = manager.selectedTool.widthRange
        let normalized = (width - range.lowerBound) / max(range.upperBound - range.lowerBound, 1)
        let dotDiameter = 5.0 + normalized * 12.0

        return Button {
            manager.setCurrentWidth(width)
        } label: {
            ZStack {
                Circle()
                    .fill(
                        isSelected
                            ? Color.accentColor.opacity(0.18)
                            : Color(uiColor: .secondarySystemFill)
                    )
                    .frame(width: 28, height: 28)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                isSelected ? Color.accentColor : Color.clear,
                                lineWidth: 1.8
                            )
                    )

                Circle()
                    .fill(
                        manager.selectedTool.isInkingTool
                            ? manager.currentSwiftUIColor
                            : Color.primary
                    )
                    .frame(width: dotDiameter, height: dotDiameter)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(String(format: "%.1f", width)) pt kalınlık")
    }

    // MARK: - Color Swatch Button

    private func colorSwatchButton(_ preset: PenColorPreset) -> some View {
        let isSelected = colorsApproximatelyEqual(manager.currentUIColor, preset.uiColor)

        return Button {
            manager.setCurrentColor(preset.uiColor)
        } label: {
            ZStack {
                Circle()
                    .fill(preset.swiftUIColor)
                    .frame(width: 25, height: 25)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                    )

                if isSelected {
                    Circle()
                        .strokeBorder(Color.accentColor, lineWidth: 2.4)
                        .frame(width: 31, height: 31)
                }
            }
            .frame(width: 31, height: 31)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.name)
    }

    // MARK: - Popovers

    private var highlighterSettingsPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Fosforlu Kalem")
                .font(.headline)

            Toggle(isOn: $manager.highlighterStraightLineLock) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Düz Çizgi Kilidi")
                        .font(.subheadline.weight(.medium))
                    Text("Metin altını çizerken otomatik düz şerit çizer")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
            }
        }
        .padding(16)
        .frame(width: 270)
    }

    private var eraserSettingsPopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Silgi Ayarları")
                .font(.headline)

            Picker("Silgi Modu", selection: $manager.eraserMode) {
                ForEach(EraserMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Text(manager.eraserMode.subtitle)
                .font(.caption)
                .foregroundStyle(Color.secondary)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Silgi Boyutu")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text("\(Int(manager.eraserWidth.rounded())) pt")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Color.secondary)
                }

                Slider(
                    value: $manager.eraserWidth,
                    in: DrawingToolKind.eraser.widthRange,
                    step: 1
                )

                HStack(spacing: 10) {
                    ForEach(DrawingToolKind.eraser.widthPresets, id: \.self) { size in
                        Button("\(Int(size)) pt") {
                            manager.eraserWidth = size
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(abs(manager.eraserWidth - size) < 1 ? Color.accentColor : nil)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 280)
    }

    private var widthSliderPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(manager.selectedTool.displayName) Kalınlığı")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(String(format: "%.1f pt", manager.currentWidth))
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(Color.accentColor)
            }

            Slider(
                value: activeWidthBinding,
                in: manager.selectedTool.widthRange
            )

            Capsule()
                .fill(
                    manager.selectedTool == .highlighter
                        ? manager.currentSwiftUIColor.opacity(0.45)
                        : (manager.selectedTool.isInkingTool ? manager.currentSwiftUIColor : Color.primary)
                )
                .frame(height: min(max(manager.currentWidth, 1.5), 24))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
        .padding(16)
        .frame(width: 250)
    }

    private var toolbarDivider: some View {
        Divider()
            .frame(height: 24)
            .padding(.horizontal, 2)
    }

    private func colorsApproximatelyEqual(_ lhs: UIColor, _ rhs: UIColor) -> Bool {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        lhs.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        rhs.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return abs(r1 - r2) < 0.04 && abs(g1 - g2) < 0.04 && abs(b1 - b2) < 0.04
    }
}

// MARK: - Distinct Custom Vector/SF Symbol Tool Nib Icons

private struct ToolNibIconView: View {
    let tool: DrawingToolKind
    let inkColor: Color
    let isSelected: Bool
    let isHighlighterStraightLocked: Bool

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            switch tool {
            case .dashedPen:
                VStack(spacing: 3) {
                    Image(systemName: "pencil.tip")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                    HStack(spacing: 2.5) {
                        Capsule().fill(inkColor).frame(width: 6, height: 2.4)
                        Capsule().fill(inkColor).frame(width: 6, height: 2.4)
                        Capsule().fill(inkColor).frame(width: 6, height: 2.4)
                    }
                }

            case .dottedPen:
                VStack(spacing: 3) {
                    Image(systemName: "pencil.tip")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                    HStack(spacing: 3) {
                        Circle().fill(inkColor).frame(width: 3.4, height: 3.4)
                        Circle().fill(inkColor).frame(width: 3.4, height: 3.4)
                        Circle().fill(inkColor).frame(width: 3.4, height: 3.4)
                        Circle().fill(inkColor).frame(width: 3.4, height: 3.4)
                    }
                }

            case .laserPointer:
                ZStack {
                    Circle()
                        .fill(inkColor.opacity(0.32))
                        .frame(width: 24, height: 24)
                    Image(systemName: "wand.and.rays")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(inkColor)
                }

            case .highlighter:
                ZStack(alignment: .topTrailing) {
                    VStack(spacing: 2) {
                        Image(systemName: "highlighter")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(inkColor.opacity(0.65))
                            .frame(width: 20, height: 4)
                    }
                    if isHighlighterStraightLocked {
                        Image(systemName: "ruler.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(Color.accentColor)
                            .offset(x: 4, y: -3)
                    }
                }

            case .crayon:
                VStack(spacing: 2) {
                    Image(systemName: "scribble.variable")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(inkColor)
                }

            case .watercolor:
                Image(systemName: "paintbrush.pointed.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(inkColor)

            case .eraser:
                Image(systemName: "eraser.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.pink.opacity(0.85))

            case .lasso:
                Image(systemName: "lasso")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)

            default:
                // Ballpoint, Fountain, Fineliner, Pencil
                Image(systemName: tool.systemImage)
                    .font(.system(size: 17, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                    .overlay(alignment: .bottomTrailing) {
                        Circle()
                            .fill(inkColor)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.1))
                            .offset(x: 5, y: 4)
                    }
            }
        }
    }
}
