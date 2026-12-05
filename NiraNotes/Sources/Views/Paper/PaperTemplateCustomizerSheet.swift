import SwiftUI

enum TemplateApplyScope: String, CaseIterable, Identifiable {
    case currentPageOnly
    case entireNotebook

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .currentPageOnly: return "Sadece Bu Sayfa"
        case .entireNotebook: return "Tüm Defter"
        }
    }
}

/// Reusable live-preview page size, orientation, template, spacing, opacity, and paper color editor
/// shared by both `NewNotebookSheet` and `PaperTemplateCustomizerSheet`.
struct PaperStyleEditorSection: View {
    @Binding var style: PaperTemplateStyle
    var showPreviewHeader: Bool = true

    private let sizeColumns = [
        GridItem(.adaptive(minimum: 112, maximum: 160), spacing: 10)
    ]

    private let templateColumns = [
        GridItem(.adaptive(minimum: 102, maximum: 144), spacing: 10)
    ]

    var body: some View {
        VStack(spacing: 18) {
            if showPreviewHeader {
                livePreviewCard
            }

            pageSizeAndOrientationCard
            templateGridCard

            if style.paperTemplate.supportsSpacingCustomization {
                spacingAndOpacityCard
            } else {
                opacityAndColorCard(includeOpacity: false)
            }

            if style.paperTemplate.supportsSpacingCustomization {
                opacityAndColorCard(includeOpacity: true)
            }
        }
    }

    // MARK: - Live Preview

    private var livePreviewCard: some View {
        VStack(spacing: 12) {
            PaperPreviewView(style: style, cornerRadius: 12)
                .frame(maxHeight: 210)
                .animation(.easeInOut(duration: 0.2), value: style.pageSizePreset)
                .animation(.easeInOut(duration: 0.2), value: style.pageOrientation)
                .animation(.easeInOut(duration: 0.15), value: style.paperColor)

            VStack(spacing: 4) {
                Text("\(style.pageSizePreset.displayName) (\(style.pageOrientation.displayName)) • \(style.paperTemplate.displayName) • \(style.paperColor.displayName)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(style.liveDensitySummary)
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Page Size & Orientation

    private var pageSizeAndOrientationCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Sayfa Boyutu")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(style.pageSizePreset.dimensionsLabel(for: style.pageOrientation))
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(columns: sizeColumns, spacing: 10) {
                    ForEach(PageSizePreset.allCases) { preset in
                        let isSelected = style.pageSizePreset == preset
                        Button {
                            style.pageSizePreset = preset
                            if preset == .widescreen16x9 {
                                style.pageOrientation = .landscape
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 4) {
                                    Text(preset.displayName)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(isSelected ? Color.accentColor : .primary)
                                    Spacer(minLength: 2)
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                Text(preset.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(
                                        isSelected
                                            ? Color.accentColor.opacity(0.12)
                                            : Color(uiColor: .tertiarySystemGroupedBackground)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .strokeBorder(
                                                isSelected ? Color.accentColor : Color.primary.opacity(0.08),
                                                lineWidth: isSelected ? 1.8 : 1
                                            )
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Sayfa Yönelimi")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker("Sayfa Yönelimi", selection: $style.pageOrientation) {
                    ForEach(PageOrientation.allCases) { orientation in
                        Label(orientation.displayName, systemImage: orientation.systemImage)
                            .tag(orientation)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Template Type Grid

    private var templateGridCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Kağıt Şablonu")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: templateColumns, spacing: 10) {
                ForEach(PaperTemplate.allCases) { template in
                    let isSelected = style.paperTemplate == template
                    Button {
                        style.paperTemplate = template
                    } label: {
                        VStack(spacing: 7) {
                            PaperPreviewView(
                                paperColor: style.paperColor,
                                paperTemplate: template,
                                pageSizePreset: style.pageSizePreset,
                                orientation: .portrait,
                                templateSpacing: style.clampedSpacing,
                                lineOpacity: style.lineOpacity,
                                cornerRadius: 8
                            )
                            .frame(height: 86)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? Color.accentColor : Color.clear,
                                        lineWidth: 2.5
                                    )
                            )

                            Text(template.displayName)
                                .font(.caption.weight(isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? Color.accentColor : .primary)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(
                                    isSelected
                                        ? Color.accentColor.opacity(0.10)
                                        : Color(uiColor: .tertiarySystemGroupedBackground)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Spacing Presets & Slider

    private var spacingAndOpacityCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Çizgi / Kare / Nokta Aralığı")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(style.liveDensitySummary)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }

            // Quick spacing presets
            HStack(spacing: 8) {
                ForEach(TemplateSpacingPreset.allCases) { preset in
                    let isSelected = abs(style.clampedSpacing - preset.spacingPoints) < 1.5
                    Button {
                        style.templateSpacing = preset.spacingPoints
                    } label: {
                        Text(preset.displayName)
                            .font(.caption.weight(isSelected ? .bold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(
                                        isSelected
                                            ? Color.accentColor
                                            : Color(uiColor: .tertiarySystemGroupedBackground)
                                    )
                            )
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Fine Slider (12 pt – 60 pt)
            HStack(spacing: 10) {
                Text("12 pt")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)

                Slider(
                    value: $style.templateSpacing,
                    in: PaperTemplateStyle.minSpacing...PaperTemplateStyle.maxSpacing,
                    step: 1
                )

                Text("60 pt")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Line Opacity & Paper Color

    @ViewBuilder
    private func opacityAndColorCard(includeOpacity: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if includeOpacity {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Çizgi Görünürlüğü (Opaklık)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Picker("Çizgi Opaklığı", selection: $style.lineOpacity) {
                        ForEach(PaperLineOpacity.allCases) { opacity in
                            Text(opacity.displayName).tag(opacity)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Kağıt Rengi")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    ForEach(PaperColor.allCases) { color in
                        let isSelected = style.paperColor == color
                        Button {
                            style.paperColor = color
                        } label: {
                            VStack(spacing: 7) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(color.swiftUIColor)
                                        .frame(height: 46)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(
                                                    isSelected ? Color.accentColor : color.borderSwiftUIColor,
                                                    lineWidth: isSelected ? 2.5 : 1
                                                )
                                        )

                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.title3)
                                            .foregroundStyle(Color.accentColor)
                                            .background(Circle().fill(.white).padding(3))
                                    }
                                }

                                Text(color.displayName)
                                    .font(.caption.weight(isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? Color.accentColor : .primary)
                            }
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }
}

/// Modal sheet presented from the editor's Page Tools menu to customize page size, orientation,
/// template type, spacing density, line opacity, and paper color with single-page or full-notebook scope.
struct PaperTemplateCustomizerSheet: View {
    let pageNumber: Int
    let totalPages: Int
    let onApply: (PaperTemplateStyle, TemplateApplyScope) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draftStyle: PaperTemplateStyle
    @State private var scope: TemplateApplyScope = .currentPageOnly

    init(
        initialStyle: PaperTemplateStyle,
        pageNumber: Int,
        totalPages: Int,
        onApply: @escaping (PaperTemplateStyle, TemplateApplyScope) -> Void
    ) {
        self.pageNumber = pageNumber
        self.totalPages = totalPages
        self.onApply = onApply
        _draftStyle = State(initialValue: initialStyle)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // Scope selector (Only this page vs Entire notebook)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Uygulama Kapsamı")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("Aktif: Sayfa \(pageNumber) / \(totalPages)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Picker("Uygulama Kapsamı", selection: $scope) {
                            ForEach(TemplateApplyScope.allCases) { item in
                                Text(item.displayName).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    )

                    PaperStyleEditorSection(style: $draftStyle)
                }
                .padding(20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Sayfa Şablonu ve Boyutu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Uygula") {
                        onApply(draftStyle, scope)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
