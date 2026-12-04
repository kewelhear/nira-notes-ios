import Foundation
import UIKit

struct GeminiModelInfo: Identifiable, Codable, Hashable, Sendable {
    /// Model identifier with the `models/` prefix stripped (e.g. `gemini-2.5-flash`).
    let id: String
    let displayName: String
    let version: String?
    let description: String?

    static let fallbackDefault = GeminiModelInfo(
        id: "gemini-flash-latest",
        displayName: "Gemini Flash (Latest)",
        version: nil,
        description: "Varsayılan hızlı ve görsel destekli Gemini modeli"
    )
}

enum TranslationLanguage: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case turkish = "Türkçe"
    case english = "İngilizce"
    case german = "Almanca"
    case french = "Fransızca"
    case spanish = "İspanyolca"
    case italian = "İtalyanca"
    case russian = "Rusça"
    case arabic = "Arapça"

    var id: String { rawValue }

    var displayName: String { rawValue }

    var languageCode: String {
        switch self {
        case .turkish: return "tr"
        case .english: return "en"
        case .german: return "de"
        case .french: return "fr"
        case .spanish: return "es"
        case .italian: return "it"
        case .russian: return "ru"
        case .arabic: return "ar"
        }
    }

    var localeLanguage: Locale.Language {
        Locale.Language(identifier: languageCode)
    }

    var promptLanguageName: String {
        switch self {
        case .turkish: return "Turkish (Türkçe)"
        case .english: return "English"
        case .german: return "German"
        case .french: return "French"
        case .spanish: return "Spanish"
        case .italian: return "Italian"
        case .russian: return "Russian"
        case .arabic: return "Arabic"
        }
    }
}

enum TextExtractionSource: String, Sendable {
    case pdfText = "PDF Metni"
    case visionOCR = "Vision OCR (Cihaz İçi)"
}

struct ExtractedPageText: Sendable {
    let paragraphs: [String]
    let source: TextExtractionSource
    let detectedLanguageCode: String?

    var fullText: String {
        paragraphs.joined(separator: "\n\n")
    }
}

enum AIChatRole: String, Hashable, Sendable {
    case user
    case model
}

struct AIChatMessage: Identifiable {
    let id: UUID
    let role: AIChatRole
    let text: String
    let attachedImage: UIImage?
    let attachedPageLabel: String?
    let timestamp: Date

    init(
        id: UUID = UUID(),
        role: AIChatRole,
        text: String,
        attachedImage: UIImage? = nil,
        attachedPageLabel: String? = nil,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.attachedImage = attachedImage
        self.attachedPageLabel = attachedPageLabel
        self.timestamp = timestamp
    }
}

enum AIQuickAction: String, CaseIterable, Identifiable {
    case summarizePage
    case ocrHandwriting
    case explainStepByStep

    var id: String { rawValue }

    var title: String {
        switch self {
        case .summarizePage:
            return "Sayfayı Özetle"
        case .ocrHandwriting:
            return "El Yazısını Metne Çevir (OCR)"
        case .explainStepByStep:
            return "Bu Soruyu Adım Adım Açıkla"
        }
    }

    var shortTitle: String {
        switch self {
        case .summarizePage:
            return "Özetle"
        case .ocrHandwriting:
            return "OCR"
        case .explainStepByStep:
            return "Adım Adım Açıkla"
        }
    }

    var systemImage: String {
        switch self {
        case .summarizePage:
            return "doc.text.magnifyingglass"
        case .ocrHandwriting:
            return "text.viewfinder"
        case .explainStepByStep:
            return "list.number"
        }
    }

    var prompt: String {
        switch self {
        case .summarizePage:
            return """
            Bu sayfadaki tüm içeriği (PDF metni, diyagramlar ve üzerindeki el yazısı notlar dahil) incele ve Türkçe olarak düzenli, maddeli, net bir özet çıkar. Önemli kavramları ve formülleri vurgula.
            """
        case .ocrHandwriting:
            return """
            Bu sayfadaki tüm el yazısı notları (ve varsa ilgili başlık/formülleri) eksiksiz şekilde dijital metne (OCR) çevir. Orijinal yapıyı, maddeleri ve matematiksel ifadeleri olabildiğince doğru koru. Ek yorum yapmadan temiz Markdown metni olarak sun.
            """
        case .explainStepByStep:
            return """
            Bu sayfadaki soruyu, problemi veya konuyu incele ve Türkçe olarak adım adım, anlaşılır bir şekilde açıkla ve çöz. Her adımda neden o işlemin yapıldığını kısaca belirt.
            """
        }
    }
}

/// Live snapshot & text extraction provider registered by each open editor pane so AI & On-Device Translation work seamlessly in single-pane and Split View modes.
@MainActor
struct EditorPaneContext {
    let documentID: UUID
    let documentTitle: String
    let pageNumber: Int
    let totalPages: Int
    let renderFullPage: () async -> UIImage?
    let captureViewport: () -> UIImage?
    let extractPageText: () async -> ExtractedPageText?

    var pageLabel: String {
        "\(documentTitle) • Sayfa \(pageNumber)/\(totalPages)"
    }
}
