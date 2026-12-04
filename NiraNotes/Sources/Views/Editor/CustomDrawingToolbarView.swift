import SwiftUI
import UIKit

/// Clean icon-first embedded custom drawing bar using distinct custom SwiftUI `Path` pen silhouettes,
/// pinned favorite tools, and a dedicated "Tüm Kalemler / Araç Paneli" (`square.grid.2x2`) button.
struct CustomDrawingToolbarView: View {
    @Bindable var manager: WorkspaceToolPickerManager

    @State private var showToolLibraryPopover: Bool = false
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

    private var activeOpacityBinding: Binding<CGFloat> {
        Binding(
            get: { manager.currentOpacity },
            set: { manager.setCurrentOpacity($0) }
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
                    // MARK: - Pinned Custom Vector Drawing Tools
                    HStack(spacing: 6) {
                        ForEach(manager.visibleToolbarTools) { tool in
                            toolIconButton(for: tool)
                        }

                        // "Tüm Kalemler / Araç Paneli" Big Popover Button
                        Button {
                            showToolLibraryPopover = true
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.13))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(Color.accentColor.opacity(0.32), lineWidth: 1)
                                    )
                                Image(systemName: "square.grid.2x2")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .frame(width: 40, height: 38)
                        }
                        .buttonStyle(.plain)
                        .popover(isPresented: $showToolLibraryPopover, arrowEdge: .top) {
                            ToolLibraryPopoverView(manager: manager) {
                                showToolLibraryPopover = false
                            }
                        }
                        .help("Tüm Kalemler ve Araç Paneli")
                    }
                    .padding(.vertical, 4)

                    // MARK: - Thickness Presets + Fine Slider (Width & Opacity)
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
                                widthAndOpacityPopover
                            }
                            .help("Kalınlık ve opaklık ayarı")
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

    // MARK: - Custom Vector Tool Button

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
                            : Color(uiColor: .secondarySystemFill).opacity(0.72)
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

                CustomToolIconView(
                    tool: tool,
                    inkColor: inkColor,
                    isSelected: isSelected,
                    isHighlighterStraightLocked: manager.highlighterStraightLineLock
                )
            }
            .frame(width: 42, height: 40)
            .scaleEffect(isSelected ? 1.05 : 1.0)
            .offset(y: isSelected ? -4.0 : 0)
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

    private var widthAndOpacityPopover: some View {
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

            if manager.selectedTool.isInkingTool {
                HStack {
                    Text("Opaklık")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(Int((manager.currentOpacity * 100).rounded()))%")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(Color.accentColor)
                }

                Slider(value: activeOpacityBinding, in: 0.15...1.0)
            }

            ToolStrokePreviewView(
                tool: manager.selectedTool,
                color: manager.currentSwiftUIColor,
                width: manager.currentWidth,
                opacity: manager.currentOpacity
            )
            .padding(.top, 2)
        }
        .padding(16)
        .frame(width: 260)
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
