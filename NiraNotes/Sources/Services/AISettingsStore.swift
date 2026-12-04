import Foundation
import Observation

@MainActor
@Observable
final class AISettingsStore {
    static let defaultModelName = "gemini-2.5-flash"
    static let suggestedModels = [
        "gemini-2.5-flash",
        "gemini-2.5-pro",
        "gemini-2.0-flash"
    ]

    private static let modelKey = "com.kewelhear.niranotes.ai.modelName"
    private static let languageKey = "com.kewelhear.niranotes.ai.targetLanguage"

    var hasAPIKey: Bool

    var modelName: String {
        didSet {
            let trimmed = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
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
        let trimmed = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultModelName : trimmed
    }

    init() {
        let savedModel = UserDefaults.standard.string(forKey: Self.modelKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.modelName = (savedModel?.isEmpty == false) ? savedModel! : Self.defaultModelName

        if let savedLang = UserDefaults.standard.string(forKey: Self.languageKey),
           let parsed = TranslationLanguage(rawValue: savedLang) {
            self.targetTranslationLanguage = parsed
        } else {
            self.targetTranslationLanguage = .turkish
        }

        self.hasAPIKey = (KeychainService.loadGeminiAPIKey() != nil)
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
}
