import Foundation
import UIKit

/// Lossless sRGB color representation for persisting pen & custom palette colors in `UserDefaults`.
struct CodableRGBA: Codable, Equatable, Hashable, Sendable {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
    let alpha: CGFloat

    init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init(uiColor: UIColor) {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 1
        if uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) {
            self.red = r
            self.green = g
            self.blue = b
            self.alpha = a
        } else if let srgb = CGColorSpace(name: CGColorSpace.sRGB),
                  let converted = uiColor.cgColor.converted(to: srgb, intent: .defaultIntent, options: nil),
                  let comps = converted.components,
                  comps.count >= 3 {
            self.red = comps[0]
            self.green = comps[1]
            self.blue = comps[2]
            self.alpha = comps.count >= 4 ? comps[3] : 1.0
        } else {
            self.red = 0.08
            self.green = 0.08
            self.blue = 0.10
            self.alpha = 1.0
        }
    }

    var uiColor: UIColor {
        UIColor(red: red, green: green, blue: blue, alpha: alpha)
    }
}

/// Complete persistent snapshot of the user's drawing toolbar state across documents & app restarts.
struct ToolPreferencesSnapshot: Codable, Sendable {
    var selectedTool: DrawingToolKind
    var previousTool: DrawingToolKind
    var previousNonEraserTool: DrawingToolKind
    var pinnedTools: [DrawingToolKind]
    var isToolPickerVisible: Bool
    var eraserMode: EraserMode
    var eraserWidth: CGFloat
    var highlighterStraightLineLock: Bool
    var toolWidths: [String: CGFloat]
    var toolOpacities: [String: CGFloat]
    var toolColors: [String: CodableRGBA]
    var recentCustomColors: [CodableRGBA]
}

/// Persists all custom pen bar & drawing tool preferences instantaneously to `UserDefaults`
/// so switching documents, PDFs, or relaunching the app always restores the exact user state.
enum ToolPreferencesStore {
    private static let snapshotKey = "com.kewelhear.niranotes.toolPreferences.v1"
    private static let legacyPinnedToolsKey = "com.kewelhear.niranotes.pinnedDrawingTools"

    static func load() -> ToolPreferencesSnapshot? {
        if let data = UserDefaults.standard.data(forKey: snapshotKey),
           let decoded = try? JSONDecoder().decode(ToolPreferencesSnapshot.self, from: data) {
            return decoded
        }
        return nil
    }

    static func loadLegacyPinnedTools() -> [DrawingToolKind]? {
        guard let data = UserDefaults.standard.data(forKey: legacyPinnedToolsKey),
              let decoded = try? JSONDecoder().decode([DrawingToolKind].self, from: data),
              !decoded.isEmpty else {
            return nil
        }
        return decoded
    }

    static func save(_ snapshot: ToolPreferencesSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: snapshotKey)
        }
    }
}
