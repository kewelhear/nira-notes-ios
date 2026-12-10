import SwiftUI

/// Spacious categorized Tool Library Popover allowing users to browse all 14 drawing tools
/// (Writing, Special Line Pens, Art & Markup, Editing), preview strokes, adjust thickness & opacity,
/// and pin/unpin favorite tools to the quick top bar.
struct ToolLibraryPopoverView: View {
    @Bindable var manager: WorkspaceToolPickerManager
    let onDismiss: () -> Void

    private let gridColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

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

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: "square.grid.2x2.fill")
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Kalem ve Araç Kütüphanesi")
                        .font(.headline)
                    Text("İstediğiniz kalemleri üst hızlı bara sabitleyebilirsiniz")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
                Spacer()
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)

            Divider()

            // Categorized Tool Grid
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(ToolCategory.allCases) { category in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 6) {
                                Image(systemName: category.systemImage)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color.accentColor)
                                Text(category.displayName)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(Color.primary)
                            }
                            .padding(.horizontal, 2)

                            LazyVGrid(columns: gridColumns, spacing: 10) {
                                ForEach(category.tools) { tool in
                                    toolLibraryCard(for: tool)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }

            Divider()

            // Bottom Active Tool Fine-Tuning Strip (Thickness + Opacity + Special Options)
            activeToolInspector
        }
        .frame(width: 540, height: 600)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    @ViewBuilder
    private func toolLibraryCard(for tool: DrawingToolKind) -> some View {
        let isSelected = manager.selectedTool == tool
        let isPinned = manager.isPinned(tool)
        let inkColor = manager.color(for: tool)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isSelected ? Color.accentColor.opacity(0.16) : Color(uiColor: .tertiarySystemFill))
                        .frame(width: 38, height: 38)
                    CustomToolIconView(
                        tool: tool,
                        inkColor: inkColor,
                        isSelected: isSelected,
                        isHighlighterStraightLocked: manager.highlighterStraightLineLock
                    )
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(tool.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Text(tool.shortDescription)
                        .font(.caption2)
                        .foregroundStyle(Color.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 4)

                // Pin / Unpin to Top Quick Bar
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        manager.togglePin(tool)
                    }
                } label: {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isPinned ? Color.accentColor : Color.secondary)
                        .frame(width: 26, height: 26)
                        .background(
                            Circle()
                                .fill(isPinned ? Color.accentColor.opacity(0.14) : Color(uiColor: .tertiarySystemFill))
                        )
                }
                .buttonStyle(.plain)
                .help(isPinned ? "Üst Bardan Çıkar" : "Üst Bara Sabitle")
            }

            // Live Stroke Preview Curve
            ToolStrokePreviewView(
                tool: tool,
                color: inkColor,
                width: manager.width(for: tool),
                opacity: manager.opacity(for: tool)
            )
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(uiColor: .systemBackground))
            )
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor : Color.primary.opacity(0.06),
                    lineWidth: isSelected ? 2.0 : 1.0
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                manager.selectedTool = tool
            }
        }
    }

    @ViewBuilder
    private var activeToolInspector: some View {
        let tool = manager.selectedTool

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                CustomToolIconView(
                    tool: tool,
                    inkColor: manager.color(for: tool),
                    isSelected: true,
                    isHighlighterStraightLocked: manager.highlighterStraightLineLock
                )
                .scaleEffect(0.85)

                Text("Seçili: \(tool.displayName)")
                    .font(.subheadline.weight(.bold))

                Spacer()

                Button {
                    manager.togglePin(tool)
                } label: {
                    Label(
                        manager.isPinned(tool) ? "Üst Barda Sabit" : "Üst Bara Sabitle",
                        systemImage: manager.isPinned(tool) ? "pin.fill" : "pin"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .tint(manager.isPinned(tool) ? Color.accentColor : nil)
            }

            if tool != .lasso {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("Kalınlık")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.secondary)
                            Spacer()
                            Text("\(DrawingToolKind.formattedWidth(manager.currentWidth)) pt")
                                .font(.caption.monospacedDigit().weight(.semibold))
                        }
                        Slider(value: activeLogWidthBinding, in: 0...1)
                    }

                    if tool.isInkingTool {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text("Opaklık")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Color.secondary)
                                Spacer()
                                Text("\(Int((manager.currentOpacity * 100).rounded()))%")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                            }
                            Slider(value: activeOpacityBinding, in: 0.15...1.0)
                        }
                    }
                }
            }

            if tool == .highlighter {
                Toggle("Düz Çizgi Kilidi (Metin Altı Çizme)", isOn: $manager.highlighterStraightLineLock)
                    .font(.caption.weight(.medium))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            } else if tool == .eraser {
                Picker("Silgi Modu", selection: $manager.eraserMode) {
                    ForEach(EraserMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }
}
