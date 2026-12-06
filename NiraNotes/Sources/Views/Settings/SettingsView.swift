import SwiftUI

struct SettingsView: View {
    @Bindable var appSettings: AppSettingsStore
    @Bindable var store: LibraryStore
    @Bindable var aiSettings: AISettingsStore

    @Environment(\.dismiss) private var dismiss

    private var isEnglish: Bool {
        appSettings.appLanguage == .english
    }

    var body: some View {
        NavigationStack {
            Form {
                // MARK: - Görünüm ve Tema
                Section(header: Text(isEnglish ? "Appearance & Theme" : "Görünüm ve Tema")) {
                    Picker(isEnglish ? "Theme Mode" : "Tema Modu", selection: $appSettings.themeMode) {
                        ForEach(AppThemeMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 10) {
                        Text(isEnglish ? "App Accent Color" : "Uygulama Vurgu Rengi")
                            .font(.subheadline)
                            .foregroundStyle(Color.secondary)

                        HStack(spacing: 14) {
                            ForEach(AppAccentColor.allCases) { accent in
                                let isSelected = appSettings.accentColor == accent
                                Button {
                                    appSettings.accentColor = accent
                                } label: {
                                    VStack(spacing: 6) {
                                        ZStack {
                                            Circle()
                                                .fill(accent.swiftUIColor)
                                                .frame(width: 34, height: 34)
                                            if isSelected {
                                                Circle()
                                                    .strokeBorder(accent.swiftUIColor, lineWidth: 2.5)
                                                    .frame(width: 42, height: 42)
                                                Image(systemName: "checkmark")
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(Color.white)
                                            }
                                        }
                                        .frame(width: 44, height: 44)

                                        Text(accent.displayName)
                                            .font(.caption2.weight(isSelected ? .bold : .medium))
                                            .foregroundStyle(isSelected ? accent.swiftUIColor : Color.secondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                // MARK: - Dil Seçimi
                Section(header: Text(isEnglish ? "Language" : "Dil Seçimi")) {
                    Picker(isEnglish ? "Interface Language" : "Uygulama Arayüz Dili", selection: $appSettings.appLanguage) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }

                    Picker(isEnglish ? "Default Translation Language" : "Varsayılan Çeviri Hedef Dili", selection: $aiSettings.targetTranslationLanguage) {
                        ForEach(TranslationLanguage.allCases) { language in
                            Text(language.displayName).tag(language)
                        }
                    }
                }

                // MARK: - Kalem ve Çizim Ayarları
                Section(
                    header: Text(isEnglish ? "Pencil & Drawing" : "Kalem ve Çizim Ayarları"),
                    footer: Text(isEnglish
                        ? "When Draw & Hold is enabled, holding the pencil tip steady for ~0.45s snaps lines, circles, rectangles, and triangles automatically."
                        : "Draw & Hold açıkken kalem ucunu çizim sonunda ~0.45 sn sabit tuttuğunuzda çizgi, daire, dikdörtgen ve üçgenler otomatik düzeltilir.")
                ) {
                    Picker(isEnglish ? "Apple Pencil Double-Tap" : "Apple Pencil Çift Dokunma", selection: $appSettings.pencilDoubleTapAction) {
                        ForEach(PencilDoubleTapAction.allCases) { action in
                            Text(action.displayName).tag(action)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(isEnglish ? "Scroll Mode" : "Kaydırma Modu")
                            .font(.body)

                        Picker(isEnglish ? "Scroll Mode" : "Kaydırma Modu", selection: $appSettings.documentScrollMode) {
                            ForEach(DocumentScrollMode.allCases) { mode in
                                Text(mode.displayName(isEnglish: isEnglish)).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        Text(
                            appSettings.documentScrollMode == .twoFingers
                                ? (isEnglish
                                    ? "Only 2 fingers can scroll and zoom. Single-finger and palm touches never move the page."
                                    : "Yalnızca 2 parmakla kaydırma ve yakınlaştırma yapılır. Tek parmak ve avuç içi sayfayı hiç oynatmaz.")
                                : (isEnglish
                                    ? "1 finger scrolls in Pencil-Only mode while 2 fingers always zoom; panning pauses during active Apple Pencil strokes."
                                    : "Sadece Kalem modunda 1 parmakla kaydırılır, 2 parmakla yakınlaştırılır; aktif Apple Pencil çizimi sırasında kaydırma engellenir.")
                        )
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                    }
                    .padding(.vertical, 2)

                    Toggle(isOn: $store.pencilOnlyMode) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isEnglish ? "Palm Rejection (Apple Pencil Only)" : "Avuç İçi Reddi (Sadece Kalem)")
                            Text(isEnglish ? "Fingers scroll and zoom while Apple Pencil draws." : "Parmaklar kaydırma/yakınlaştırma, Apple Pencil çizim yapar.")
                                .font(.caption)
                                .foregroundStyle(Color.secondary)
                        }
                    }

                    Toggle(isOn: $appSettings.drawAndHoldEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isEnglish ? "Draw & Hold Shape Snap" : "Draw & Hold Şekil Düzeltme")
                            Text(isEnglish ? "Hold steady after drawing to snap perfect shapes." : "Çizip basılı tutunca otomatik geometrik şekil düzeltme.")
                                .font(.caption)
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }

                // MARK: - Defter Varsayılanları
                Section(header: Text(isEnglish ? "Notebook Defaults" : "Defter Varsayılanları")) {
                    Picker(isEnglish ? "Default Paper Template" : "Varsayılan Kağıt Türü", selection: $appSettings.defaultPaperTemplate) {
                        ForEach(PaperTemplate.allCases) { template in
                            Label(template.displayName, systemImage: template.systemImage)
                                .tag(template)
                        }
                    }

                    Picker(isEnglish ? "Default Paper Color" : "Varsayılan Kağıt Rengi", selection: $appSettings.defaultPaperColor) {
                        ForEach(PaperColor.allCases) { color in
                            Text(color.displayName).tag(color)
                        }
                    }
                }

                // MARK: - Gemini AI Ayarları (Alt Menü)
                Section(header: Text("Yapay Zeka")) {
                    NavigationLink {
                        GeminiAISettingsDetailView(aiSettings: aiSettings)
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(appSettings.accentColor.swiftUIColor.opacity(0.16))
                                    .frame(width: 32, height: 32)
                                Image(systemName: "sparkles")
                                    .foregroundStyle(appSettings.accentColor.swiftUIColor)
                                    .font(.subheadline.weight(.semibold))
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Gemini AI Ayarları")
                                    .font(.body.weight(.medium))
                                Text(aiSettings.hasAPIKey
                                     ? "API Anahtarı Kayıtlı • \(aiSettings.effectiveModelName)"
                                     : "API anahtarı, dinamik model listesi ve bağlantı testi")
                                    .font(.caption)
                                    .foregroundStyle(Color.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                // MARK: - Hakkında
                Section(header: Text(isEnglish ? "About Nira Notes" : "Nira Notes Hakkında")) {
                    LabeledContent(isEnglish ? "Version" : "Sürüm", value: "2.0.0")
                    LabeledContent(isEnglish ? "Storage" : "Depolama", value: "Yerel (On-Device) + iOS Keychain")
                }
            }
            .navigationTitle(isEnglish ? "Settings" : "Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEnglish ? "Done" : "Bitti") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}

// MARK: - Gemini AI Settings Submenu (Keychain API Key, Dynamic Models, Connection Test)

struct GeminiAISettingsDetailView: View {
    @Bindable var aiSettings: AISettingsStore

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
        Form {
            // MARK: - Gemini API Key (Keychain)
            Section(
                header: Text("Gemini API Anahtarı"),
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

            // MARK: - Dynamic Model Picker
            Section(header: Text("Model Seçimi")) {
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
        }
        .navigationTitle("Gemini AI Ayarları")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            apiKeyInput = aiSettings.loadAPIKey()
            if aiSettings.hasAPIKey && aiSettings.availableModels.isEmpty {
                Task {
                    await refreshModels(using: apiKeyInput)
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
