import SwiftUI
import Translation
import UIKit

struct TranslatedTextBlock: Identifiable, Hashable, Sendable {
    let id: UUID
    let originalText: String
    let translatedText: String
    /// Normalized rect in top-left origin [0...1] within the exact visual page bounds.
    let normalizedRect: CGRect
}

/// Native UIKit overlay placed directly inside a page's canonical coordinate container (`bounds == pageSize`).
/// Because it lives inside the zoomed `UIScrollView` page view, every translated text box stays
/// pixel-locked to its exact original text bounds at any zoom (0.75x–4x) and scroll position,
/// uses a 100% opaque page-matched background so original text never bleeds through,
/// and dynamically fits typography inside the box so text never overflows onto charts or formulas.
final class PageTranslationOverlayUIView: UIView {
    private var blocks: [TranslatedTextBlock] = []
    private var pageBackgroundUIColor: UIColor = .white
    private var pageTextUIColor: UIColor = .black
    private var boxViews: [UIView] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = true
    }

    func configure(
        blocks: [TranslatedTextBlock],
        backgroundColor: UIColor,
        textColor: UIColor,
        isVisible: Bool
    ) {
        self.blocks = blocks
        self.pageBackgroundUIColor = backgroundColor
        self.pageTextUIColor = textColor
        self.isHidden = !isVisible || blocks.isEmpty
        rebuildBoxes()
    }

    func setOverlayVisible(_ visible: Bool) {
        self.isHidden = !visible || blocks.isEmpty
    }

    func clear() {
        blocks = []
        for v in boxViews { v.removeFromSuperview() }
        boxViews.removeAll()
        isHidden = true
    }

    func applyZoomScale(_ zoomScale: CGFloat) {
        let screenScale = window?.screen.scale ?? UIScreen.main.scale
        let targetScale = min(max(zoomScale * screenScale, screenScale), 6.0)
        for container in boxViews {
            if let label = container.viewWithTag(101) as? UILabel {
                label.contentScaleFactor = targetScale
                label.layer.contentsScale = targetScale
                label.setNeedsDisplay()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if !blocks.isEmpty && bounds.width > 10 && bounds.height > 10 {
            layoutExistingBoxes()
        }
    }

    private func rebuildBoxes() {
        for v in boxViews { v.removeFromSuperview() }
        boxViews.removeAll()
        guard !blocks.isEmpty else { return }

        for block in blocks {
            let container = UIView()
            // 100% opaque page-matched fill completely masks underlying source text
            container.backgroundColor = pageBackgroundUIColor.withAlphaComponent(1.0)
            container.layer.cornerRadius = 2.0
            container.clipsToBounds = true
            container.isUserInteractionEnabled = false

            let label = UILabel()
            label.text = block.translatedText
            label.textColor = pageTextUIColor
            label.numberOfLines = 0
            label.lineBreakMode = .byTruncatingTail
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.45
            label.baselineAdjustment = .alignCenters
            label.tag = 101
            container.addSubview(label)

            addSubview(container)
            boxViews.append(container)
        }

        layoutExistingBoxes()
    }

    private func layoutExistingBoxes() {
        let w = bounds.width
        let h = bounds.height
        guard w > 10, h > 10 else { return }

        for (index, block) in blocks.enumerated() where index < boxViews.count {
            let container = boxViews[index]
            let nr = block.normalizedRect

            // Slight 1.5 pt expansion cleanly covers ascenders/descenders without encroaching on charts
            let rawX = nr.minX * w - 1.5
            let rawY = nr.minY * h - 1.0
            let rawW = nr.width * w + 3.0
            let rawH = nr.height * h + 2.0

            let clampedX = max(0, min(rawX, w - 12))
            let clampedY = max(0, min(rawY, h - 10))
            let clampedW = max(12, min(rawW, w - clampedX))
            let clampedH = max(10, min(rawH, h - clampedY))

            container.frame = CGRect(x: clampedX, y: clampedY, width: clampedW, height: clampedH)

            if let label = container.viewWithTag(101) as? UILabel {
                let insetRect = container.bounds.insetBy(dx: 2.0, dy: 1.0)
                label.frame = insetRect
                let fittedSize = Self.bestFittingFontSize(
                    for: block.translatedText,
                    in: insetRect.size
                )
                label.font = UIFont.systemFont(ofSize: fittedSize, weight: .regular)
            }
        }
    }

    /// Computes the largest font size (between 6.5 pt and 20 pt) so `text` fits completely
    /// inside `boxSize` without overflowing onto surrounding diagrams or formulas.
    private static func bestFittingFontSize(for text: String, in boxSize: CGSize) -> CGFloat {
        guard boxSize.width > 8, boxSize.height > 6 else { return 8.0 }

        var low: CGFloat = 6.5
        var high: CGFloat = min(max(boxSize.height * 0.78, 8.0), 20.0)
        var best: CGFloat = low

        let constraint = CGSize(width: boxSize.width, height: .greatestFiniteMagnitude)
        for _ in 0..<8 {
            let mid = (low + high) * 0.5
            let font = UIFont.systemFont(ofSize: mid, weight: .regular)
            let measured = (text as NSString).boundingRect(
                with: constraint,
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font],
                context: nil
            )
            if measured.height <= boxSize.height + 1.0 {
                best = mid
                low = mid
            } else {
                high = mid
            }
        }
        return best
    }
}

/// Floating top control pill + Apple iOS 18 `TranslationSession` runner for In-Place Page Translation.
/// Translates positioned text blocks and emits the resulting `[TranslatedTextBlock]` directly onto
/// the page's native `PageTranslationOverlayUIView`, with instant Original/Translated toggle.
struct InPlaceTranslationControlBar: View {
    let positionedPage: PositionedPageText
    @Bindable var aiSettings: AISettingsStore
    @Binding var showTranslated: Bool
    let onBlocksTranslated: ([TranslatedTextBlock]) -> Void
    let onDismiss: () -> Void

    @State private var selectedLanguage: TranslationLanguage
    @State private var translationConfig: TranslationSession.Configuration?
    @State private var isTranslating: Bool = true
    @State private var errorMessage: String?

    init(
        positionedPage: PositionedPageText,
        aiSettings: AISettingsStore,
        showTranslated: Binding<Bool>,
        onBlocksTranslated: @escaping ([TranslatedTextBlock]) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.positionedPage = positionedPage
        self.aiSettings = aiSettings
        self._showTranslated = showTranslated
        self.onBlocksTranslated = onBlocksTranslated
        self.onDismiss = onDismiss
        _selectedLanguage = State(initialValue: aiSettings.targetTranslationLanguage)
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "globe")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)

            if isTranslating {
                ProgressView()
                    .controlSize(.small)
                Text("Yerinde çevriliyor...")
                    .font(.caption.weight(.semibold))
            } else if let errorMessage {
                Text(errorMessage)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.red)
                    .lineLimit(2)
            } else {
                Text(showTranslated ? "Yerinde Çeviri" : "Orijinal Sayfa")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.primary)

                Button {
                    showTranslated.toggle()
                } label: {
                    Label(
                        showTranslated ? "Orijinali Göster" : "Çeviriyi Göster",
                        systemImage: showTranslated ? "eye" : "text.bubble.fill"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
            }

            Picker("Dil", selection: $selectedLanguage) {
                ForEach(TranslationLanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .controlSize(.mini)
            .onChange(of: selectedLanguage) { _, newLang in
                aiSettings.targetTranslationLanguage = newLang
                triggerTranslation(for: newLang)
            }

            Button {
                onDismiss()
            } label: {
                Label("Çeviriyi Kapat", systemImage: "xmark.circle.fill")
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .foregroundStyle(Color.secondary)
            }
            .buttonStyle(.plain)
            .help("Yerinde Çeviriyi Kapat")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.14), radius: 10, x: 0, y: 4)
        .padding(.top, 10)
        .padding(.horizontal, 16)
        .onAppear {
            triggerTranslation(for: selectedLanguage)
        }
        .translationTask(translationConfig) { session in
            await performInPlaceTranslation(using: session)
        }
    }

    private func triggerTranslation(for targetLanguage: TranslationLanguage) {
        isTranslating = true
        errorMessage = nil

        let sourceLang: Locale.Language?
        if let code = positionedPage.detectedLanguageCode,
           code != targetLanguage.languageCode {
            sourceLang = Locale.Language(identifier: code)
        } else {
            sourceLang = nil
        }

        if var existing = translationConfig,
           existing.source == sourceLang,
           existing.target == targetLanguage.localeLanguage {
            existing.invalidate()
            translationConfig = existing
        } else {
            translationConfig = TranslationSession.Configuration(
                source: sourceLang,
                target: targetLanguage.localeLanguage
            )
        }
    }

    @MainActor
    private func performInPlaceTranslation(using session: TranslationSession) async {
        let sourceBlocks = positionedPage.blocks.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !sourceBlocks.isEmpty else {
            errorMessage = "Bu sayfada çevrilecek metin bulunamadı."
            isTranslating = false
            return
        }

        do {
            if translationConfig?.source != nil {
                try await session.prepareTranslation()
            }

            let requests: [TranslationSession.Request] = sourceBlocks.enumerated().map { idx, block in
                TranslationSession.Request(sourceText: block.text, clientIdentifier: "\(idx)")
            }

            let responses = try await session.translations(from: requests)
            var mapped: [TranslatedTextBlock] = []
            mapped.reserveCapacity(sourceBlocks.count)

            for (idx, block) in sourceBlocks.enumerated() {
                let targetText = idx < responses.count ? responses[idx].targetText : block.text
                mapped.append(
                    TranslatedTextBlock(
                        id: block.id,
                        originalText: block.text,
                        translatedText: targetText,
                        normalizedRect: block.normalizedRect
                    )
                )
            }

            isTranslating = false
            showTranslated = true
            onBlocksTranslated(mapped)
        } catch {
            errorMessage = "Çeviri başarısız: \(error.localizedDescription)"
            isTranslating = false
        }
    }
}
