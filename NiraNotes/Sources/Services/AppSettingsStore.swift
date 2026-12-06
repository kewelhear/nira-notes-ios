import Foundation
import Observation
import SwiftUI

enum AppThemeMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "Sistem"
        case .light: return "Açık"
        case .dark: return "Koyu"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum AppAccentColor: String, CaseIterable, Identifiable, Codable, Sendable {
    case navy
    case coral
    case emerald
    case purple

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .navy: return "Lacivert"
        case .coral: return "Mercan"
        case .emerald: return "Zümrüt"
        case .purple: return "Mor"
        }
    }

    var swiftUIColor: Color {
        switch self {
        case .navy: return Color(red: 0.14, green: 0.27, blue: 0.54)
        case .coral: return Color(red: 0.91, green: 0.37, blue: 0.29)
        case .emerald: return Color(red: 0.10, green: 0.54, blue: 0.36)
        case .purple: return Color(red: 0.43, green: 0.25, blue: 0.78)
        }
    }
}

enum AppLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case turkish = "tr"
    case english = "en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .turkish: return "Türkçe"
        case .english: return "English"
        }
    }

    var locale: Locale {
        Locale(identifier: rawValue)
    }
}

enum PencilDoubleTapAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case switchToEraser
    case switchToLastTool
    case disabled

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .switchToEraser: return "Silgiye Geç"
        case .switchToLastTool: return "Son Kaleme Dön"
        case .disabled: return "Kapalı"
        }
    }
}

enum DocumentScrollMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case oneFinger
    case twoFingers

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .oneFinger: return "1 Parmak"
        case .twoFingers: return "2 Parmak"
        }
    }

    func displayName(isEnglish: Bool) -> String {
        switch self {
        case .oneFinger: return isEnglish ? "1 Finger" : "1 Parmak"
        case .twoFingers: return isEnglish ? "2 Fingers" : "2 Parmak"
        }
    }
}

struct PortalBookmark: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var title: String
    var urlString: String
    var systemImage: String

    init(
        id: UUID = UUID(),
        title: String,
        urlString: String,
        systemImage: String = "globe"
    ) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.systemImage = systemImage
    }

    static let defaults: [PortalBookmark] = [
        PortalBookmark(
            title: "Üniversite Portalı / OBS",
            urlString: "https://www.google.com/search?q=universite+ogrenci+bilgi+sistemi",
            systemImage: "graduationcap.fill"
        ),
        PortalBookmark(
            title: "Ders Notları / LMS",
            urlString: "https://scholar.google.com",
            systemImage: "books.vertical.fill"
        ),
        PortalBookmark(
            title: "arXiv Makaleler",
            urlString: "https://arxiv.org",
            systemImage: "doc.text.fill"
        ),
        PortalBookmark(
            title: "Wikipedia",
            urlString: "https://tr.wikipedia.org",
            systemImage: "book.closed.fill"
        )
    ]
}

@MainActor
@Observable
final class AppSettingsStore {
    private static let themeKey = "com.kewelhear.niranotes.app.themeMode"
    private static let accentKey = "com.kewelhear.niranotes.app.accentColor"
    private static let languageKey = "com.kewelhear.niranotes.app.language"
    private static let doubleTapKey = "com.kewelhear.niranotes.app.pencilDoubleTap"
    private static let scrollModeKey = "com.kewelhear.niranotes.app.documentScrollMode"
    private static let drawAndHoldKey = "com.kewelhear.niranotes.app.drawAndHold"
    private static let defaultTemplateKey = "com.kewelhear.niranotes.app.defaultPaperTemplate"
    private static let defaultColorKey = "com.kewelhear.niranotes.app.defaultPaperColor"
    private static let bookmarksKey = "com.kewelhear.niranotes.app.portalBookmarks"

    var themeMode: AppThemeMode {
        didSet {
            UserDefaults.standard.set(themeMode.rawValue, forKey: Self.themeKey)
        }
    }

    var accentColor: AppAccentColor {
        didSet {
            UserDefaults.standard.set(accentColor.rawValue, forKey: Self.accentKey)
        }
    }

    var appLanguage: AppLanguage {
        didSet {
            UserDefaults.standard.set(appLanguage.rawValue, forKey: Self.languageKey)
        }
    }

    var pencilDoubleTapAction: PencilDoubleTapAction {
        didSet {
            UserDefaults.standard.set(pencilDoubleTapAction.rawValue, forKey: Self.doubleTapKey)
        }
    }

    var documentScrollMode: DocumentScrollMode {
        didSet {
            UserDefaults.standard.set(documentScrollMode.rawValue, forKey: Self.scrollModeKey)
        }
    }

    var drawAndHoldEnabled: Bool {
        didSet {
            UserDefaults.standard.set(drawAndHoldEnabled, forKey: Self.drawAndHoldKey)
        }
    }

    var defaultPaperTemplate: PaperTemplate {
        didSet {
            UserDefaults.standard.set(defaultPaperTemplate.rawValue, forKey: Self.defaultTemplateKey)
        }
    }

    var defaultPaperColor: PaperColor {
        didSet {
            UserDefaults.standard.set(defaultPaperColor.rawValue, forKey: Self.defaultColorKey)
        }
    }

    var portalBookmarks: [PortalBookmark] {
        didSet {
            if let data = try? JSONEncoder().encode(portalBookmarks) {
                UserDefaults.standard.set(data, forKey: Self.bookmarksKey)
            }
        }
    }

    init() {
        let defaults = UserDefaults.standard

        self.themeMode = defaults.string(forKey: Self.themeKey)
            .flatMap(AppThemeMode.init(rawValue:)) ?? .system

        self.accentColor = defaults.string(forKey: Self.accentKey)
            .flatMap(AppAccentColor.init(rawValue:)) ?? .navy

        self.appLanguage = defaults.string(forKey: Self.languageKey)
            .flatMap(AppLanguage.init(rawValue:)) ?? .turkish

        self.pencilDoubleTapAction = defaults.string(forKey: Self.doubleTapKey)
            .flatMap(PencilDoubleTapAction.init(rawValue:)) ?? .switchToEraser

        self.documentScrollMode = defaults.string(forKey: Self.scrollModeKey)
            .flatMap(DocumentScrollMode.init(rawValue:)) ?? .oneFinger

        if defaults.object(forKey: Self.drawAndHoldKey) != nil {
            self.drawAndHoldEnabled = defaults.bool(forKey: Self.drawAndHoldKey)
        } else {
            self.drawAndHoldEnabled = true
        }

        self.defaultPaperTemplate = defaults.string(forKey: Self.defaultTemplateKey)
            .flatMap(PaperTemplate.init(rawValue:)) ?? .lined

        self.defaultPaperColor = defaults.string(forKey: Self.defaultColorKey)
            .flatMap(PaperColor.init(rawValue:)) ?? .white

        if let data = defaults.data(forKey: Self.bookmarksKey),
           let decoded = try? JSONDecoder().decode([PortalBookmark].self, from: data),
           !decoded.isEmpty {
            self.portalBookmarks = decoded
        } else {
            self.portalBookmarks = PortalBookmark.defaults
        }
    }

    func addPortalBookmark(title: String, urlString: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleanURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty else { return }
        if !cleanURL.lowercased().hasPrefix("http://") && !cleanURL.lowercased().hasPrefix("https://") {
            cleanURL = "https://" + cleanURL
        }
        let finalTitle = cleanTitle.isEmpty ? (URL(string: cleanURL)?.host ?? cleanURL) : cleanTitle
        let item = PortalBookmark(title: finalTitle, urlString: cleanURL, systemImage: "bookmark.fill")
        portalBookmarks.insert(item, at: 0)
    }

    func removePortalBookmark(id: UUID) {
        portalBookmarks.removeAll { $0.id == id }
    }
}
