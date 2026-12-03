import Foundation
import SwiftUI

enum FolderColor: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case indigo
    case blue
    case teal
    case green
    case amber
    case orange
    case rose
    case purple
    case slate

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .indigo: return "Çivit"
        case .blue: return "Mavi"
        case .teal: return "Turkuaz"
        case .green: return "Yeşil"
        case .amber: return "Kehribar"
        case .orange: return "Turuncu"
        case .rose: return "Gül"
        case .purple: return "Mor"
        case .slate: return "Arduvaz"
        }
    }

    var swiftUIColor: Color {
        switch self {
        case .indigo: return Color(red: 0.29, green: 0.37, blue: 0.87)
        case .blue: return Color(red: 0.14, green: 0.52, blue: 0.96)
        case .teal: return Color(red: 0.08, green: 0.65, blue: 0.68)
        case .green: return Color(red: 0.19, green: 0.69, blue: 0.38)
        case .amber: return Color(red: 0.92, green: 0.67, blue: 0.12)
        case .orange: return Color(red: 0.94, green: 0.45, blue: 0.18)
        case .rose: return Color(red: 0.88, green: 0.28, blue: 0.43)
        case .purple: return Color(red: 0.56, green: 0.32, blue: 0.88)
        case .slate: return Color(red: 0.42, green: 0.47, blue: 0.54)
        }
    }
}

struct NoteFolder: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var color: FolderColor
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        color: FolderColor = .indigo,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.createdAt = createdAt
    }
}
