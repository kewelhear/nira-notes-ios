import SwiftUI
import Translation
import UIKit

struct FullPageTranslationRequest: Identifiable {
    let id = UUID()
    let extracted: ExtractedPageText
    let sourceLabel: String
}

/// On-device full-page translation sheet powered exclusively by Apple's iOS 18 `Translation` framework
/// (`TranslationSession` + `.translationTask`). Requires no API key, no quota, and automatically triggers
/// iPadOS language pack downloads when needed.
struct TranslationPopoverView: View {
    let request: FullPageTranslationRequest
    @Bindable var aiSettings: AISettingsStore
    let onSelectRegionTranslate: () -> Void
    let onDismiss: () -> Void

    @State private var selectedLanguage: TranslationLanguage
    @State private var translationConfig: TranslationSession.Configuration?
    @State private var translatedParagraphs: [String] = []
    @State private var isTranslating: Bool = true
    @State private var errorMessage: String?
    @State private var showOriginalAlongside: Bool = false
    @State private var didCopy: Bool = false
    @State private var showSystemFallbackPopover: Bool = false

    init(
        request: FullPageTranslationRequest,
        aiSettings: AISettingsStore,
        onSelectRegionTranslate: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.request = request
        self.aiSettings = aiSettings
        self.onSelectRegionTranslate = onSelectRegionTranslate
        self.onDismiss = onDismiss
        _selectedLanguage = State(initialValue: aiSettings.targetTranslationLanguage)
    }

    private var combinedTranslatedText: String {
        translatedParagraphs.joined(separator: "\n\n")
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Header
            HStack(spacing: 10) {
                Image(systemName: "globe")
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Yerel Sayfa Çevirisi")
                        .font(.subheadline.weight(.bold))
                    HStack(spacing: 5) {
                        Text(request.sourceLabel)
                        Text("•")
                        Text(request.extracted.source.rawValue)
                    }
                    .font(.caption2)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                }

                Spacer()

                Picker("Hedef Dil", selection: $selectedLanguage) {
                    ForEach(TranslationLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .onChange(of: selectedLanguage) { _, newLang in
                    aiSettings.targetTranslationLanguage = newLang
                    triggerTranslation(for: newLang)
                }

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

            // Display Mode Strip
            HStack(spacing: 10) {
                Label("Cihaz İçi Apple Çeviri (Sınırsız)", systemImage: "iphone.gen3")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.secondary)

                Spacer()

                Toggle("Orijinal + Çeviri", isOn: $showOriginalAlongside)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.caption)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(uiColor: .secondarySystemGroupedBackground))

            Divider()

            // Content Scroll Area
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if isTranslating {
                        VStack(spacing: 12) {
                            ProgressView()
                                .controlSize(.regular)
                            Text("\(selectedLanguage.displayName) diline cihaz üzerinde çevriliyor...")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color.secondary)
                            Text("Dil paketi henüz yüklü değilse iPadOS indirme onayı isteyecektir.")
                                .font(.caption)
                                .foregroundStyle(Color.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                    } else if let errorMessage {
                        VStack(alignment: .leading, spacing: 12) {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline)
                                .foregroundStyle(Color.red)

                            HStack(spacing: 10) {
                                Button("Tekrar Dene") {
                                    triggerTranslation(for: selectedLanguage)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)

                                Button("Sistem Çevirisinde Aç") {
                                    showSystemFallbackPopover = true
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .padding(.vertical, 8)
                    } else if !translatedParagraphs.isEmpty {
                        ForEach(Array(translatedParagraphs.enumerated()), id: \.offset) { index, translated in
                            VStack(alignment: .leading, spacing: 6) {
                                if showOriginalAlongside, index < request.extracted.paragraphs.count {
                                    Text(request.extracted.paragraphs[index])
                                        .font(.caption)
                                        .foregroundStyle(Color.secondary)
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(Color(uiColor: .tertiarySystemFill))
                                        )
                                }

                                Text(translated)
                                    .font(.body)
                                    .foregroundStyle(Color.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            if index < translatedParagraphs.count - 1 {
                                Divider()
                                    .opacity(0.45)
                            }
                        }
                    }
                }
                .padding(16)
            }

            Divider()

            // Bottom Action Bar
            HStack(spacing: 10) {
                Button {
                    onSelectRegionTranslate()
                } label: {
                    Label("Bölge Seçerek Çevir", systemImage: "crop")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                if !translatedParagraphs.isEmpty {
                    Button {
                        UIPasteboard.general.string = combinedTranslatedText
                        didCopy = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                            didCopy = false
                        }
                    } label: {
                        Label(
                            didCopy ? "Kopyalandı" : "Çeviriyi Kopyala",
                            systemImage: didCopy ? "checkmark" : "doc.on.doc"
                        )
                        .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
        }
        .frame(maxWidth: 580, maxHeight: 620)
        .background(Color(uiColor: .systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 10)
        .onAppear {
            triggerTranslation(for: selectedLanguage)
        }
        .translationTask(translationConfig) { session in
            await performOnDeviceTranslation(using: session)
        }
        .translationPresentation(
            isPresented: $showSystemFallbackPopover,
            text: request.extracted.fullText
        )
    }

    private func triggerTranslation(for targetLanguage: TranslationLanguage) {
        isTranslating = true
        errorMessage = nil
        translatedParagraphs = []

        // If source language was confidently detected and differs from target, pass it so iOS can prompt download cleanly;
        // otherwise pass source: nil for automatic detection.
        let sourceLang: Locale.Language?
        if let code = request.extracted.detectedLanguageCode,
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
    private func performOnDeviceTranslation(using session: TranslationSession) async {
        let paragraphs = request.extracted.paragraphs.filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !paragraphs.isEmpty else {
            errorMessage = "Bu sayfada çevrilecek metin bulunamadı."
            isTranslating = false
            return
        }

        do {
            // Proactively trigger system language pack download approval when source & target are known
            if translationConfig?.source != nil {
                try await session.prepareTranslation()
            }

            let requests: [TranslationSession.Request] = paragraphs.enumerated().map { idx, text in
                TranslationSession.Request(sourceText: text, clientIdentifier: "\(idx)")
            }

            let responses = try await session.translations(from: requests)
            translatedParagraphs = responses.map(\.targetText)
            isTranslating = false
        } catch {
            // If prepareTranslation/batch failed with a language detection issue, fallback to single-string translate
            do {
                let single = try await session.translate(request.extracted.fullText)
                translatedParagraphs = single.targetText
                    .components(separatedBy: "\n\n")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                if translatedParagraphs.isEmpty {
                    translatedParagraphs = [single.targetText]
                }
                isTranslating = false
            } catch let fallbackError {
                errorMessage = "Cihaz içi çeviri tamamlanamadı: \(fallbackError.localizedDescription)"
                isTranslating = false
            }
        }
    }
}
