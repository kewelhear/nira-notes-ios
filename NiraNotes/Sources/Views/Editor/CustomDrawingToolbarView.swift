import SwiftUI
import UIKit

/// Embedded horizontal scrollable custom pen and drawing toolbar replacing Apple's floating `PKToolPicker`.
struct CustomDrawingToolbarView: View {
    @Bindable var manager: WorkspaceToolPickerManager

    @State private var showEraserPopover: Bool = false
    @State private var showWidthPopover: Bool = false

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
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                // MARK: - Drawing Tools
                HStack(spacing: 4) {
                    ForEach(DrawingToolKind.allCases) { tool in
                        toolButton(for: tool)
                    }
                }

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
                            HStack(spacing: 4) {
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
                    HStack(spacing: 5) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Ekle")
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        Capsule()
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
                            .frame(width: 32, height: 32)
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
                            .frame(width: 32, height: 32)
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
            .padding(.vertical, 7)
        }
        .background(.bar)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    // MARK: - Tool Button

    @ViewBuilder
    private func toolButton(for tool: DrawingToolKind) -> some View {
        let isSelected = manager.selectedTool == tool

        Button {
            if tool == .eraser && isSelected {
                showEraserPopover = true
            } else {
                manager.selectedTool = tool
                if tool == .eraser {
                    // Easy discoverability: second tap opens eraser options, or tap chevron
                }
            }
        } label: {
            HStack(spacing: 5) {
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: tool.systemImage)
                        .font(.system(size: 15, weight: isSelected ? .semibold : .regular))

                    if tool.isInkingTool {
                        Circle()
                            .fill(manager.color(for: tool))
                            .frame(width: 7, height: 7)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.white, lineWidth: 1)
                            )
                            .offset(x: 3, y: 2)
                    }
                }

                Text(tool.displayName)
                    .font(.caption.weight(isSelected ? .bold : .medium))

                if tool == .eraser {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .opacity(0.75)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(
                        isSelected
                            ? Color.accentColor
                            : Color(uiColor: .secondarySystemFill)
                    )
            )
            .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .popover(
            isPresented: Binding(
                get: { tool == .eraser && showEraserPopover },
                set: { if !$0 { showEraserPopover = false } }
            ),
            arrowEdge: .top
        ) {
            eraserSettingsPopover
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
                    .frame(width: 26, height: 26)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                    )

                if isSelected {
                    Circle()
                        .strokeBorder(Color.accentColor, lineWidth: 2.5)
                        .frame(width: 32, height: 32)
                }
            }
            .frame(width: 32, height: 32)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.name)
    }

    // MARK: - Popovers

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

            // Live stroke preview line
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
