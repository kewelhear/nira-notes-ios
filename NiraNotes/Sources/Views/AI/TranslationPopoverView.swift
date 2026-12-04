import SwiftUI
import UIKit

struct TranslationRequestItem: Identifiable {
    let id = UUID()
    let image: UIImage
    let isFullPage: Bool
    let sourceLabel: String
}

/// Floating translation card/popover displaying cropped/page preview, live Gemini academic translation, language switcher, and copy action.
struct TranslationPopoverView: View {
    let request: TranslationRequestItem
    @Bindable var aiSettings: AISettingsStore
    let onSelectAnotherRegion: () -> Void
    let onOpenSettings: () -> Void
    let onDismiss: () -> Void

    @State private var selectedLanguage: TranslationLanguage
    @State private var translatedText: String?
    @State private var isTranslating: Bool = false
    @State private var errorMessage: String?
    @State private var didCopy: Bool = false

    init(
        request: TranslationRequestItem,
        aiSettings: AISettingsStore,
        onSelectAnotherRegion: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.request = request
        self.aiSettings = aiSettings
        self.onSelectAnotherRegion = onSelectAnotherRegion
        self.onOpenSettings = onOpenSettings
        self.onDismiss = onDismiss
        _selectedLanguage = State(initialValue: aiSettings.targetTranslationLanguage)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 10) {
                Image(systemName: "globe")
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 1) {
                    Text(request.isFullPage ? "Sayfa Çevirisi" : "Bölge Çevirisi")
                        .font(.subheadline.weight(.bold))
                    Text(request.sourceLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Picker("Dil", selection: $selectedLanguage) {
                    ForEach(TranslationLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .onChange(of: selectedLanguage) { _, newLang in
                    aiSettings.targetTranslationLanguage = newLang
                    runTranslation(language: newLang)
                }

                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Compact preview of the cropped region or page
                    HStack(spacing: 12) {
                        Image(uiImage: request.image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 92)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                            )

                        Spacer(minLength: 0)
                    }

                    if isTranslating {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("\(selectedLanguage.displayName) diline çevriliyor...")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 14)
                    } else if let errorMessage {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline)
                                .foregroundStyle(.red)

                            HStack(spacing: 10) {
                                Button("Tekrar Dene") {
                                    runTranslation(language: selectedLanguage)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)

                                if !aiSettings.hasAPIKey {
                                    Button("Ayarları Aç") {
                                        onOpenSettings()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }
                        .padding(.vertical, 8)
                    } else if let translatedText {
                        MarkdownMessageView(markdown: translatedText)
                    }
                }
                .padding(16)
            }

            Divider()

            // Bottom action bar
            HStack(spacing: 10) {
                Button {
                    onSelectAnotherRegion()
                } label: {
                    Label("Yeni Bölge Seç", systemImage: "crop")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                if let translatedText {
                    Button {
                        UIPasteboard.general.string = translatedText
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
        .frame(maxWidth: 500, maxHeight: 540)
        .background(Color(uiColor: .systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 10)
        .task(id: request.id) {
            runTranslation(language: selectedLanguage)
        }
    }

    private func runTranslation(language: TranslationLanguage) {
        let apiKey = aiSettings.loadAPIKey()
        guard !apiKey.isEmpty else {
            errorMessage = GeminiClientError.missingAPIKey.localizedDescription
            return
        }

        isTranslating = true
        errorMessage = nil
        translatedText = nil

        let model = aiSettings.effectiveModelName

        Task {
            do {
                let result = try await GeminiClient.translateImage(
                    request.image,
                    targetLanguage: language,
                    isFullPage: request.isFullPage,
                    apiKey: apiKey,
                    model: model
                )
                translatedText = result
                isTranslating = false
            } catch {
                errorMessage = error.localizedDescription
                isTranslating = false
            }
        }
    }
}
