import Foundation
import Observation

@MainActor
@Observable
final class AISettingsStore {
    static let defaultModelName = "gemini-flash-latest"

    private static let modelKey = "com.kewelhear.niranotes.ai.modelName"
    private static let languageKey = "com.kewelhear.niranotes.ai.targetLanguage"
    private static let cachedModelsKey = "com.kewelhear.niranotes.ai.cachedModels"

    var hasAPIKey: Bool

    var availableModels: [GeminiModelInfo] {
        didSet {
            saveCachedModels()
        }
    }

    var modelName: String {
        didSet {
            let trimmed = Self.cleanModelID(modelName)
            UserDefaults.standard.set(
                trimmed.isEmpty ? Self.defaultModelName : trimmed,
                forKey: Self.modelKey
            )
        }
    }

    var targetTranslationLanguage: TranslationLanguage {
        didSet {
            UserDefaults.standard.set(targetTranslationLanguage.rawValue, forKey: Self.languageKey)
        }
    }

    var effectiveModelName: String {
        let trimmed = Self.cleanModelID(modelName)
        return trimmed.isEmpty ? Self.defaultModelName : trimmed
    }

    /// Always returns a non-empty list containing the currently selected model so SwiftUI `Picker` selection is always valid.
    var pickerModels: [GeminiModelInfo] {
        var list = availableModels
        if list.isEmpty {
            list = [.fallbackDefault]
        }
        let currentID = effectiveModelName
        if !list.contains(where: { $0.id == currentID }) {
            let entry = currentID == Self.defaultModelName
                ? GeminiModelInfo.fallbackDefault
                : GeminiModelInfo(id: currentID, displayName: currentID, version: nil, description: nil)
            list.insert(entry, at: 0)
        }
        return list
    }

    init() {
        let savedModel = UserDefaults.standard.string(forKey: Self.modelKey)
            .map(Self.cleanModelID)
        self.modelName = (savedModel?.isEmpty == false) ? savedModel! : Self.defaultModelName

        if let savedLang = UserDefaults.standard.string(forKey: Self.languageKey),
           let parsed = TranslationLanguage(rawValue: savedLang) {
            self.targetTranslationLanguage = parsed
        } else {
            self.targetTranslationLanguage = .turkish
        }

        if let data = UserDefaults.standard.data(forKey: Self.cachedModelsKey),
           let decoded = try? JSONDecoder().decode([GeminiModelInfo].self, from: data) {
            self.availableModels = decoded
        } else {
            self.availableModels = []
        }

        self.hasAPIKey = (KeychainService.loadGeminiAPIKey() != nil)
    }

    func updateAvailableModels(_ models: [GeminiModelInfo]) {
        guard !models.isEmpty else { return }
        availableModels = models

        let currentID = effectiveModelName
        if !models.contains(where: { $0.id == currentID }) {
            if models.contains(where: { $0.id == Self.defaultModelName }) {
                modelName = Self.defaultModelName
            } else if let first = models.first {
                modelName = first.id
            }
        }
    }

    func loadAPIKey() -> String {
        KeychainService.loadGeminiAPIKey() ?? ""
    }

    func saveAPIKey(_ rawKey: String) throws {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try KeychainService.deleteGeminiAPIKey()
            hasAPIKey = false
        } else {
            try KeychainService.saveGeminiAPIKey(trimmed)
            hasAPIKey = true
        }
    }

    func clearAPIKey() throws {
        try KeychainService.deleteGeminiAPIKey()
        hasAPIKey = false
    }

    static func cleanModelID(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("models/") {
            return String(trimmed.dropFirst("models/".count))
        }
        return trimmed
    }

    private func saveCachedModels() {
        if let data = try? JSONEncoder().encode(availableModels) {
            UserDefaults.standard.set(data, forKey: Self.cachedModelsKey)
        }
    }
}
