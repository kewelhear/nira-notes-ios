import SwiftUI

struct SettingsView: View {
    @Bindable var aiSettings: AISettingsStore

    @Environment(\.dismiss) private var dismiss

    @State private var apiKeyInput: String = ""
    @State private var revealAPIKey: Bool = false
    @State private var saveBannerMessage: String?
    @State private var saveErrorMessage: String?

    @State private var isLoadingModels: Bool = false
    @State private var modelStatusMessage: String?
    @State private var modelErrorMessage: String?

    @State private var isTestingConnection: Bool = false
    @State private var testResultMessage: String?
    @State private var testResultSucceeded: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                // MARK: - Gemini API Key (Keychain)
                Section(
                    header: Text("Gemini AI Ayarları"),
                    footer: Text("Ücretsiz veya ücretli Gemini API anahtarınızı Google AI Studio (aistudio.google.com) üzerinden oluşturabilirsiniz.")
                ) {
                    HStack(spacing: 10) {
                        Image(systemName: aiSettings.hasAPIKey ? "checkmark.shield.fill" : "key.fill")
                            .foregroundStyle(aiSettings.hasAPIKey ? Color.green : Color.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(aiSettings.hasAPIKey ? "API Anahtarı Keychain'de Kayıtlı" : "API Anahtarı Girilmedi")
                                .font(.subheadline.weight(.semibold))
                            Text("Anahtarınız yalnızca bu cihazın şifreli iOS Keychain alanında saklanır.")
                                .font(.caption)
                                .foregroundStyle(Color.secondary)
                        }
                    }
                    .padding(.vertical, 4)

                    HStack(spacing: 8) {
                        Group {
                            if revealAPIKey {
                                TextField("AIza...", text: $apiKeyInput)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .font(.system(.body, design: .monospaced))
                            } else {
                                SecureField("Google AI Studio Gemini API Key", text: $apiKeyInput)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .font(.system(.body, design: .monospaced))
                            }
                        }

                        Button {
                            revealAPIKey.toggle()
                        } label: {
                            Image(systemName: revealAPIKey ? "eye.slash" : "eye")
                                .foregroundStyle(Color.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 12) {
                        Button {
                            saveKeyAndRefreshModels()
                        } label: {
                            Label("Keychain'e Kaydet", systemImage: "lock.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if aiSettings.hasAPIKey {
                            Button(role: .destructive) {
                                deleteKey()
                            } label: {
                                Label("Sil", systemImage: "trash")
                                    .font(.subheadline)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.vertical, 4)

                    if let saveBannerMessage {
                        Label(saveBannerMessage, systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.green)
                    }

                    if let saveErrorMessage {
                        Label(saveErrorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.red)
                    }
                }

                // MARK: - Dynamic Model Picker & Translation Preferences
                Section(header: Text("Model ve Çeviri")) {
                    HStack(spacing: 10) {
                        Picker("Gemini Modeli", selection: $aiSettings.modelName) {
                            ForEach(aiSettings.pickerModels) { model in
                                Text(model.displayName).tag(model.id)
                            }
                        }
                        .pickerStyle(.menu)

                        Button {
                            Task {
                                await refreshModels(using: effectiveKeyForRequests)
                            }
                        } label: {
                            if isLoadingModels {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Label("Modelleri Yenile", systemImage: "arrow.clockwise")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isLoadingModels || effectiveKeyForRequests.isEmpty)
                    }

                    HStack {
                        Text("API Model Kimliği")
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                        Spacer()
                        Text(aiSettings.effectiveModelName)
                            .font(.caption.monospaced())
                            .foregroundStyle(Color.secondary)
                    }

                    if let modelStatusMessage {
                        Label(modelStatusMessage, systemImage: "checkmark.circle")
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                    } else if aiSettings.availableModels.isEmpty {
                        Label(
                            "Varsayılan çevrimdışı model: \(AISettingsStore.defaultModelName)",
                            systemImage: "sparkles"
                        )
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                    }

                    if let modelErrorMessage {
                        Label(modelErrorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(Color.red)
                    }

                    Picker("Varsayılan Çeviri Dili", selection: $aiSettings.targetTranslationLanguage) {
                        ForEach(TranslationLanguage.allCases) { language in
                            Text(language.displayName).tag(language)
                        }
                    }
                }

                // MARK: - Connection Test
                Section(header: Text("Bağlantı Doğrulama")) {
                    Button {
                        runConnectionTest()
                    } label: {
                        HStack(spacing: 10) {
                            if isTestingConnection {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "bolt.horizontal.circle.fill")
                                    .foregroundStyle(Color.accentColor)
                            }
                            Text(isTestingConnection ? "Bağlantı Test Ediliyor..." : "Bağlantıyı Test Et")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(isTestingConnection || effectiveKeyForRequests.isEmpty)

                    if let testResultMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: testResultSucceeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                .foregroundStyle(testResultSucceeded ? Color.green : Color.red)
                            Text(testResultMessage)
                                .font(.caption)
                                .foregroundStyle(testResultSucceeded ? Color.primary : Color.red)
                        }
                        .padding(.vertical, 2)
                    }
                }

                // MARK: - App Info
                Section(header: Text("Nira Notes Hakkında")) {
                    LabeledContent("Sürüm", value: "1.0.0 (Faz 3)")
                    LabeledContent("Depolama", value: "Yerel (On-Device) + iOS Keychain")
                }
            }
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bitti") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                apiKeyInput = aiSettings.loadAPIKey()
                if aiSettings.hasAPIKey && aiSettings.availableModels.isEmpty {
                    Task {
                        await refreshModels(using: apiKeyInput)
                    }
                }
            }
        }
    }

    private var effectiveKeyForRequests: String {
        let typed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? aiSettings.loadAPIKey() : typed
    }

    private func saveKeyAndRefreshModels() {
        saveBannerMessage = nil
        saveErrorMessage = nil
        do {
            try aiSettings.saveAPIKey(apiKeyInput)
            saveBannerMessage = "API anahtarı Keychain'e güvenle kaydedildi."
            let key = aiSettings.loadAPIKey()
            if !key.isEmpty {
                Task {
                    await refreshModels(using: key)
                }
            }
        } catch {
            saveErrorMessage = error.localizedDescription
        }
    }

    private func deleteKey() {
        saveBannerMessage = nil
        saveErrorMessage = nil
        testResultMessage = nil
        modelStatusMessage = nil
        modelErrorMessage = nil
        do {
            try aiSettings.clearAPIKey()
            apiKeyInput = ""
            saveBannerMessage = "API anahtarı Keychain'den silindi."
        } catch {
            saveErrorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func refreshModels(using apiKey: String) async {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty, !isLoadingModels else { return }

        isLoadingModels = true
        modelErrorMessage = nil
        modelStatusMessage = nil

        do {
            let models = try await GeminiClient.fetchAvailableModels(apiKey: trimmedKey)
            if models.isEmpty {
                modelErrorMessage = "Uygun Gemini modeli bulunamadı. Varsayılan model kullanılacak."
            } else {
                aiSettings.updateAvailableModels(models)
                modelStatusMessage = "\(models.count) Gemini modeli güncellendi."
            }
        } catch {
            modelErrorMessage = error.localizedDescription
        }

        isLoadingModels = false
    }

    private func runConnectionTest() {
        let keyToTest = effectiveKeyForRequests
        guard !keyToTest.isEmpty else { return }

        if keyToTest != aiSettings.loadAPIKey() {
            try? aiSettings.saveAPIKey(keyToTest)
        }

        isTestingConnection = true
        testResultMessage = nil
        let startTime = Date()

        Task {
            // Automatically refresh available models list when testing connection
            await refreshModels(using: keyToTest)

            let model = aiSettings.effectiveModelName
            do {
                let reply = try await GeminiClient.testConnection(apiKey: keyToTest, model: model)
                let elapsed = String(format: "%.1f sn", Date().timeIntervalSince(startTime))
                isTestingConnection = false
                testResultSucceeded = true
                testResultMessage = "\(model) yanıt verdi (\(elapsed)): \(reply)"
            } catch {
                isTestingConnection = false
                testResultSucceeded = false
                testResultMessage = error.localizedDescription
            }
        }
    }
}
