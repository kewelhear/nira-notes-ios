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
    @State private var tooltipText: String?
    @State private var availableWidth: CGFloat = 0

    private var activeColorBinding: Binding<Color> {
        Binding(
            get: { manager.currentSwiftUIColor },
            set: { manager.setCurrentColor($0, recordCustomPalette: true) }
        )
    }

    private var activeLogWidthBinding: Binding<CGFloat> {
        Binding(
            get: { manager.selectedTool.sliderPosition(for: manager.currentWidth) },
            set: { manager.setCurrentWidth(manager.selectedTool.width(forSliderPosition: $0)) }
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
                HStack(spacing: 0) {
                    toolbarPillContent
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(minWidth: availableWidth, alignment: .center)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                if abs(availableWidth - newWidth) > 0.5 {
                    availableWidth = newWidth
                }
            }
            .background(.bar)
            .overlay(alignment: .bottom) {
                Divider()
            }

            // Floating long-press tool name hint pill
            if let tip = tooltipText {
                Text(tip)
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

    private var toolbarPillContent: some View {
        HStack(spacing: 10) {
            // MARK: - Pinned Custom Vector Drawing Tools + Regional Screenshot Tool
            HStack(spacing: 6) {
                ForEach(manager.visibleToolbarTools) { tool in
                    toolIconButton(for: tool)
                }

                // Regional Screenshot / Snipping Tool right beside Lasso
                screenshotToolButton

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

            // MARK: - Thickness Presets + Logarithmic Fine Slider (Width & Opacity)
            if manager.selectedTool != .lasso && !manager.isScreenshotModeActive {
                toolbarDivider

                HStack(spacing: 5) {
                    ForEach(manager.selectedTool.widthPresets, id: \.self) { preset in
                        thicknessPresetButton(preset)
                    }

                    Button {
                        showWidthPopover = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.caption)
                            Text(DrawingToolKind.formattedWidth(manager.currentWidth))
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

            // MARK: - Color Palette + Recent Custom Colors + ColorPicker
            if manager.selectedTool.isInkingTool && !manager.isScreenshotModeActive {
                toolbarDivider

                HStack(spacing: 6) {
                    ForEach(activePalette) { preset in
                        colorSwatchButton(preset)
                    }

                    ForEach(Array(manager.recentCustomColors.prefix(2).enumerated()), id: \.offset) { _, rgba in
                        let uiColor = rgba.uiColor
                        if !activePalette.contains(where: { colorsApproximatelyEqual($0.uiColor, uiColor) }) {
                            colorSwatchButton(
                                PenColorPreset(
                                    id: "custom-\(rgba.red)-\(rgba.green)-\(rgba.blue)",
                                    name: "Özel Renk",
                                    uiColor: uiColor
                                )
                            )
                        }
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
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.95))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
        )
    }

    // MARK: - Custom Vector Tool Button

    @ViewBuilder
    private func toolIconButton(for tool: DrawingToolKind) -> some View {
        let isSelected = (manager.selectedTool == tool) && !manager.isScreenshotModeActive
        let inkColor = manager.color(for: tool)

        Button {
            if tool == .eraser && isSelected {
                showEraserPopover = true
            } else if tool == .highlighter && isSelected {
                showHighlighterPopover = true
            } else {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                    manager.isScreenshotModeActive = false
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
                    showTooltip(tool.displayName)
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

    // MARK: - Regional Screenshot / Snipping Tool Button

    private var screenshotToolButton: some View {
        let isActive = manager.isScreenshotModeActive

        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                manager.toggleScreenshotMode()
            }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        isActive
                            ? Color.accentColor.opacity(0.20)
                            : Color(uiColor: .secondarySystemFill).opacity(0.72)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                isActive ? Color.accentColor : Color.clear,
                                lineWidth: isActive ? 1.8 : 0
                            )
                    )
                    .shadow(
                        color: isActive ? Color.accentColor.opacity(0.32) : Color.clear,
                        radius: isActive ? 6 : 0,
                        x: 0,
                        y: isActive ? 3 : 0
                    )

                Image(systemName: "crop")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isActive ? Color.accentColor : Color.primary)
            }
            .frame(width: 42, height: 40)
            .scaleEffect(isActive ? 1.05 : 1.0)
            .offset(y: isActive ? -4.0 : 0)
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isActive)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.4)
                .onEnded { _ in
                    showTooltip("Ekran Görüntüsü (Bölge Kırp)")
                }
        )
        .accessibilityLabel("Ekran Görüntüsü Al")
        .help("Bölgesel Ekran Görüntüsü / Kırpma Aracı")
    }

    private func showTooltip(_ text: String) {
        withAnimation(.easeInOut(duration: 0.15)) {
            tooltipText = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            if tooltipText == text {
                withAnimation(.easeInOut(duration: 0.2)) {
                    tooltipText = nil
                }
            }
        }
    }

    // MARK: - Thickness Preset Button

    private func thicknessPresetButton(_ width: CGFloat) -> some View {
        let tolerance = max(width * 0.14, 0.08)
        let isSelected = abs(manager.currentWidth - width) <= tolerance
        let normalized = manager.selectedTool.sliderPosition(for: width)
        let dotDiameter = 4.0 + normalized * 13.0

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
        .accessibilityLabel("\(DrawingToolKind.formattedWidth(width)) pt kalınlık")
        .help("\(DrawingToolKind.formattedWidth(width)) pt")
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
        let range = manager.selectedTool.widthRange
        let presets = manager.selectedTool.widthPresets

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(manager.selectedTool.displayName) Kalınlığı")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(DrawingToolKind.formattedWidth(manager.currentWidth)) pt")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(spacing: 4) {
                Slider(value: activeLogWidthBinding, in: 0...1)

                HStack {
                    Text("\(DrawingToolKind.formattedWidth(range.lowerBound)) pt")
                    Spacer()
                    Text("Hassas Ölçek")
                    Spacer()
                    Text("\(DrawingToolKind.formattedWidth(range.upperBound)) pt")
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Color.secondary)
            }

            if !presets.isEmpty {
                HStack(spacing: 6) {
                    ForEach(presets, id: \.self) { preset in
                        let tol = max(preset * 0.14, 0.08)
                        let active = abs(manager.currentWidth - preset) <= tol
                        Button(DrawingToolKind.formattedWidth(preset)) {
                            manager.setCurrentWidth(preset)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(active ? Color.accentColor : nil)
                    }
                }
            }

            if manager.selectedTool.isInkingTool {
                Divider()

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
        .frame(width: 288)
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
