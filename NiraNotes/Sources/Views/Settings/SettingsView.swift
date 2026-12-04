import SwiftUI

struct SettingsView: View {
    @Bindable var aiSettings: AISettingsStore

    @Environment(\.dismiss) private var dismiss

    @State private var apiKeyInput: String = ""
    @State private var revealAPIKey: Bool = false
    @State private var saveBannerMessage: String?
    @State private var saveErrorMessage: String?

    @State private var isTestingConnection: Bool = false
    @State private var testResultMessage: String?
    @State private var testResultSucceeded: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                // MARK: - Gemini API Key (Keychain)
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: aiSettings.hasAPIKey ? "checkmark.shield.fill" : "key.fill")
                            .foregroundStyle(aiSettings.hasAPIKey ? .green : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(aiSettings.hasAPIKey ? "API Anahtarı Keychain'de Kayıtlı" : "API Anahtarı Girilmedi")
                                .font(.subheadline.weight(.semibold))
                            Text("Anahtarınız yalnızca bu cihazın şifreli iOS Keychain alanında saklanır.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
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
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 12) {
                        Button {
                            saveKey()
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
                            .foregroundStyle(.green)
                    }

                    if let saveErrorMessage {
                        Label(saveErrorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("Gemini AI Ayarları")
                } footer: {
                    Text("Ücretsiz veya ücretli Gemini API anahtarınızı Google AI Studio (aistudio.google.com) üzerinden oluşturabilirsiniz.")
                }

                // MARK: - Model & Translation Preferences
                Section("Model ve Çeviri") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Gemini Model Adı")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        TextField("gemini-2.5-flash", text: $aiSettings.modelName)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.body, design: .monospaced))
                            .textFieldStyle(.roundedBorder)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(AISettingsStore.suggestedModels, id: \.self) { model in
                                    Button {
                                        aiSettings.modelName = model
                                    } label: {
                                        Text(model)
                                            .font(.caption.monospaced().weight(.medium))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(
                                                Capsule()
                                                    .fill(
                                                        aiSettings.effectiveModelName == model
                                                            ? Color.accentColor
                                                            : Color(uiColor: .secondarySystemFill)
                                                    )
                                            )
                                            .foregroundStyle(
                                                aiSettings.effectiveModelName == model ? .white : .primary
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                    .padding(.vertical, 4)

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
                    .disabled(isTestingConnection || effectiveKeyForTest.isEmpty)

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
                Section("Nira Notes Hakkında") {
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
            }
        }
    }

    private var effectiveKeyForTest: String {
        let typed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? aiSettings.loadAPIKey() : typed
    }

    private func saveKey() {
        saveBannerMessage = nil
        saveErrorMessage = nil
        do {
            try aiSettings.saveAPIKey(apiKeyInput)
            saveBannerMessage = "API anahtarı Keychain'e güvenle kaydedildi."
        } catch {
            saveErrorMessage = error.localizedDescription
        }
    }

    private func deleteKey() {
        saveBannerMessage = nil
        saveErrorMessage = nil
        testResultMessage = nil
        do {
            try aiSettings.clearAPIKey()
            apiKeyInput = ""
            saveBannerMessage = "API anahtarı Keychain'den silindi."
        } catch {
            saveErrorMessage = error.localizedDescription
        }
    }

    private func runConnectionTest() {
        let keyToTest = effectiveKeyForTest
        guard !keyToTest.isEmpty else { return }

        // Auto-save unsaved typed key if different so user doesn't lose it after successful test
        if keyToTest != aiSettings.loadAPIKey() {
            try? aiSettings.saveAPIKey(keyToTest)
        }

        isTestingConnection = true
        testResultMessage = nil
        let model = aiSettings.effectiveModelName
        let startTime = Date()

        Task {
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
