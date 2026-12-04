import SwiftUI
import Translation

struct TranslatedTextBlock: Identifiable, Hashable, Sendable {
    let id: UUID
    let originalText: String
    let translatedText: String
    /// Normalized rect in top-left origin [0...1] within the page bounds.
    let normalizedRect: CGRect
}

/// On-device In-Place Page Overlay Translation (Google Lens / Safari page translation style).
/// Renders translated text blocks directly over the original text's coordinates on the open page
/// using Apple's iOS 18 `TranslationSession`, with instant Original/Translated toggle and close bar.
struct InPlaceTranslationOverlayView: View {
    let positionedPage: PositionedPageText
    let pageBackgroundColor: Color
    let pageTextColor: Color
    let sourceLabel: String
    @Bindable var aiSettings: AISettingsStore
    let onDismiss: () -> Void

    @State private var selectedLanguage: TranslationLanguage
    @State private var translationConfig: TranslationSession.Configuration?
    @State private var translatedBlocks: [TranslatedTextBlock] = []
    @State private var isTranslating: Bool = true
    @State private var showTranslated: Bool = true
    @State private var errorMessage: String?

    init(
        positionedPage: PositionedPageText,
        pageBackgroundColor: Color,
        pageTextColor: Color,
        sourceLabel: String,
        aiSettings: AISettingsStore,
        onDismiss: @escaping () -> Void
    ) {
        self.positionedPage = positionedPage
        self.pageBackgroundColor = pageBackgroundColor
        self.pageTextColor = pageTextColor
        self.sourceLabel = sourceLabel
        self.aiSettings = aiSettings
        self.onDismiss = onDismiss
        _selectedLanguage = State(initialValue: aiSettings.targetTranslationLanguage)
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Directly positioned translated text boxes matching original text bounding boxes
            if showTranslated && !translatedBlocks.isEmpty {
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        ForEach(translatedBlocks) { block in
                            let rect = CGRect(
                                x: block.normalizedRect.minX * geo.size.width,
                                y: block.normalizedRect.minY * geo.size.height,
                                width: max(block.normalizedRect.width * geo.size.width, 44),
                                height: max(block.normalizedRect.height * geo.size.height, 18)
                            )
                            let fittedFontSize = estimatedFontSize(
                                for: block.translatedText,
                                in: rect.size
                            )

                            Text(block.translatedText)
                                .font(.system(size: fittedFontSize, weight: .medium))
                                .foregroundStyle(pageTextColor)
                                .minimumScaleFactor(0.32)
                                .multilineTextAlignment(.leading)
                                .lineSpacing(1.5)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .frame(
                                    width: rect.width + 6,
                                    height: rect.height + 4,
                                    alignment: .topLeading
                                )
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(pageBackgroundColor.opacity(0.94))
                                        .shadow(color: Color.black.opacity(0.06), radius: 2, x: 0, y: 1)
                                )
                                .position(x: rect.midX, y: rect.midY)
                        }
                    }
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            // Floating Top Control Pill (Original / Translated toggle, Language Picker, Close)
            VStack(spacing: 8) {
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

                        // Original / Translated single-tap toggle
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                showTranslated.toggle()
                            }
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
                        Label("Kapat", systemImage: "xmark.circle.fill")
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
            }
            .padding(.top, 12)
            .padding(.horizontal, 16)
        }
        .onAppear {
            triggerTranslation(for: selectedLanguage)
        }
        .translationTask(translationConfig) { session in
            await performInPlaceTranslation(using: session)
        }
    }

    private func estimatedFontSize(for text: String, in size: CGSize) -> CGFloat {
        let charCount = max(CGFloat(text.count), 1)
        let area = max(size.width * size.height, 100)
        // Heuristic: area per character ~ 0.62 * fontSize^2
        let areaEstimate = sqrt(area / (charCount * 0.68))
        let heightCap = max(size.height * 0.72, 10)
        return min(max(min(areaEstimate, heightCap), 9.5), 24.0)
    }

    private func triggerTranslation(for targetLanguage: TranslationLanguage) {
        isTranslating = true
        errorMessage = nil
        translatedBlocks = []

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

            translatedBlocks = mapped
            isTranslating = false
            showTranslated = true
        } catch {
            errorMessage = "Çeviri başarısız: \(error.localizedDescription)"
            isTranslating = false
        }
    }
}
