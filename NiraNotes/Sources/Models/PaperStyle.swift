import SwiftUI
import UIKit

enum PaperColor: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case white
    case cream
    case black
    case gray

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .white: return "Beyaz"
        case .cream: return "Krem"
        case .black: return "Siyah"
        case .gray: return "Gri"
        }
    }

    var isDark: Bool {
        self == .black
    }

    var uiColor: UIColor {
        switch self {
        case .white:
            return UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1.0)
        case .cream:
            return UIColor(red: 0.980, green: 0.957, blue: 0.902, alpha: 1.0)
        case .black:
            return UIColor(red: 0.086, green: 0.086, blue: 0.098, alpha: 1.0)
        case .gray:
            return UIColor(red: 0.910, green: 0.918, blue: 0.929, alpha: 1.0)
        }
    }

    var swiftUIColor: Color {
        Color(uiColor: uiColor)
    }

    var lineUIColor: UIColor {
        switch self {
        case .white:
            return UIColor(red: 0.78, green: 0.83, blue: 0.90, alpha: 0.75)
        case .cream:
            return UIColor(red: 0.76, green: 0.71, blue: 0.62, alpha: 0.65)
        case .black:
            return UIColor(red: 0.42, green: 0.44, blue: 0.50, alpha: 0.55)
        case .gray:
            return UIColor(red: 0.62, green: 0.65, blue: 0.70, alpha: 0.70)
        }
    }

    var majorLineUIColor: UIColor {
        switch self {
        case .white:
            return UIColor(red: 0.60, green: 0.69, blue: 0.82, alpha: 0.85)
        case .cream:
            return UIColor(red: 0.64, green: 0.57, blue: 0.47, alpha: 0.80)
        case .black:
            return UIColor(red: 0.58, green: 0.60, blue: 0.68, alpha: 0.75)
        case .gray:
            return UIColor(red: 0.47, green: 0.50, blue: 0.56, alpha: 0.85)
        }
    }

    var marginLineUIColor: UIColor {
        switch self {
        case .white, .cream, .gray:
            return UIColor(red: 0.86, green: 0.44, blue: 0.47, alpha: 0.65)
        case .black:
            return UIColor(red: 0.85, green: 0.42, blue: 0.46, alpha: 0.60)
        }
    }

    var borderSwiftUIColor: Color {
        switch self {
        case .white, .cream, .gray:
            return Color.black.opacity(0.14)
        case .black:
            return Color.white.opacity(0.22)
        }
    }
}

enum PaperTemplate: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case blank
    case lined
    case grid
    case millimeter
    case dotted
    case cornell

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .blank: return "Boş"
        case .lined: return "Çizgili"
        case .grid: return "Kareli"
        case .millimeter: return "Milimetrik"
        case .dotted: return "Noktalı"
        case .cornell: return "Cornell"
        }
    }

    var systemImage: String {
        switch self {
        case .blank: return "doc"
        case .lined: return "line.3.horizontal"
        case .grid: return "grid"
        case .millimeter: return "squareshape.split.3x3"
        case .dotted: return "circle.grid.3x3"
        case .cornell: return "rectangle.split.2x2"
        }
    }
}

enum PageOrientation: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case portrait
    case landscape

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .portrait: return "Dikey"
        case .landscape: return "Yatay"
        }
    }

    var systemImage: String {
        switch self {
        case .portrait: return "rectangle.portrait"
        case .landscape: return "rectangle"
        }
    }

    /// Standard A4-proportioned logical canvas size for crisp iPad drawing.
    var pageSize: CGSize {
        switch self {
        case .portrait:
            return CGSize(width: 792, height: 1120)
        case .landscape:
            return CGSize(width: 1120, height: 792)
        }
    }

    var aspectRatio: CGFloat {
        pageSize.width / pageSize.height
    }
}
