import CoreGraphics
import SwiftUI
import UIKit

enum PaperColor: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case white
    case cream
    case gray
    case black

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .white: return "Beyaz"
        case .cream: return "Krem"
        case .gray: return "Gri"
        case .black: return "Koyu"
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
            return UIColor(red: 0.75, green: 0.81, blue: 0.89, alpha: 0.75)
        case .cream:
            return UIColor(red: 0.74, green: 0.68, blue: 0.59, alpha: 0.68)
        case .black:
            return UIColor(red: 0.44, green: 0.47, blue: 0.54, alpha: 0.58)
        case .gray:
            return UIColor(red: 0.60, green: 0.63, blue: 0.69, alpha: 0.72)
        }
    }

    var majorLineUIColor: UIColor {
        switch self {
        case .white:
            return UIColor(red: 0.56, green: 0.66, blue: 0.80, alpha: 0.86)
        case .cream:
            return UIColor(red: 0.62, green: 0.54, blue: 0.44, alpha: 0.82)
        case .black:
            return UIColor(red: 0.60, green: 0.63, blue: 0.72, alpha: 0.78)
        case .gray:
            return UIColor(red: 0.45, green: 0.48, blue: 0.55, alpha: 0.86)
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

    func scaledColor(_ base: UIColor, opacity: PaperLineOpacity) -> UIColor {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 1
        base.getRed(&r, green: &g, blue: &b, alpha: &a)
        let scaledAlpha = min(max(a * opacity.alphaMultiplier, 0.08), 1.0)
        return UIColor(red: r, green: g, blue: b, alpha: scaledAlpha)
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

    var supportsSpacingCustomization: Bool {
        self != .blank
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

    /// Spacious default A4 logical canvas size for comfortable iPad handwriting & equations.
    var pageSize: CGSize {
        PageSizePreset.a4.size(for: self)
    }

    var aspectRatio: CGFloat {
        pageSize.width / pageSize.height
    }
}

enum PageSizePreset: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case a4
    case a3
    case a5
    case b5
    case usLetter
    case widescreen16x9

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .a4: return "A4"
        case .a3: return "A3"
        case .a5: return "A5"
        case .b5: return "B5"
        case .usLetter: return "US Letter"
        case .widescreen16x9: return "16:9 Geniş"
        }
    }

    var subtitle: String {
        switch self {
        case .a4: return "Ferah Standart"
        case .a3: return "Geniş / Mühendislik"
        case .a5: return "Kompakt"
        case .b5: return "Orta Boy"
        case .usLetter: return "8.5 × 11 in"
        case .widescreen16x9: return "Sunum / Yatay"
        }
    }

    var defaultOrientation: PageOrientation {
        switch self {
        case .widescreen16x9:
            return .landscape
        default:
            return .portrait
        }
    }

    /// Portrait base dimensions (width <= height) in logical points.
    var portraitBaseSize: CGSize {
        switch self {
        case .a4:
            return CGSize(width: 840, height: 1188)
        case .a3:
            return CGSize(width: 1188, height: 1680)
        case .a5:
            return CGSize(width: 595, height: 842)
        case .b5:
            return CGSize(width: 708, height: 1000)
        case .usLetter:
            return CGSize(width: 850, height: 1100)
        case .widescreen16x9:
            return CGSize(width: 720, height: 1280)
        }
    }

    func size(for orientation: PageOrientation) -> CGSize {
        let base = portraitBaseSize
        switch orientation {
        case .portrait:
            return base
        case .landscape:
            return CGSize(width: base.height, height: base.width)
        }
    }

    func aspectRatio(for orientation: PageOrientation) -> CGFloat {
        let s = size(for: orientation)
        return s.width / max(s.height, 1)
    }

    func dimensionsLabel(for orientation: PageOrientation) -> String {
        let s = size(for: orientation)
        return "\(Int(s.width))×\(Int(s.height)) pt"
    }
}

enum PaperLineOpacity: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case subtle
    case medium
    case prominent

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .subtle: return "Hafif"
        case .medium: return "Orta"
        case .prominent: return "Belirgin"
        }
    }

    var alphaMultiplier: CGFloat {
        switch self {
        case .subtle: return 0.45
        case .medium: return 0.85
        case .prominent: return 1.28
        }
    }
}

enum TemplateSpacingPreset: String, CaseIterable, Identifiable, Hashable, Sendable {
    case veryTight
    case tight5mm
    case standard7mm
    case wide10mm

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .veryTight: return "Çok Sık"
        case .tight5mm: return "Sık (5 mm)"
        case .standard7mm: return "Standart (7 mm)"
        case .wide10mm: return "Geniş (10 mm)"
        }
    }

    var spacingPoints: CGFloat {
        switch self {
        case .veryTight: return 16
        case .tight5mm: return 22
        case .standard7mm: return 30
        case .wide10mm: return 42
        }
    }
}

/// Complete, self-contained stationery configuration for a notebook or an individual page.
struct PaperTemplateStyle: Codable, Hashable, Sendable {
    static let minSpacing: CGFloat = 12
    static let maxSpacing: CGFloat = 60
    static let defaultSpacing: CGFloat = 30

    var paperColor: PaperColor
    var paperTemplate: PaperTemplate
    var pageSizePreset: PageSizePreset
    var pageOrientation: PageOrientation
    var templateSpacing: CGFloat
    var lineOpacity: PaperLineOpacity

    init(
        paperColor: PaperColor = .white,
        paperTemplate: PaperTemplate = .lined,
        pageSizePreset: PageSizePreset = .a4,
        pageOrientation: PageOrientation = .portrait,
        templateSpacing: CGFloat = PaperTemplateStyle.defaultSpacing,
        lineOpacity: PaperLineOpacity = .medium
    ) {
        self.paperColor = paperColor
        self.paperTemplate = paperTemplate
        self.pageSizePreset = pageSizePreset
        self.pageOrientation = pageOrientation
        self.templateSpacing = min(max(templateSpacing, Self.minSpacing), Self.maxSpacing)
        self.lineOpacity = lineOpacity
    }

    var clampedSpacing: CGFloat {
        min(max(templateSpacing, Self.minSpacing), Self.maxSpacing)
    }

    var pageSize: CGSize {
        pageSizePreset.size(for: pageOrientation)
    }

    var aspectRatio: CGFloat {
        pageSize.width / max(pageSize.height, 1)
    }

    /// Live human-readable summary showing spacing in pt and estimated rows/cells that fit on the page.
    var liveDensitySummary: String {
        let sp = clampedSpacing
        let ptInt = Int(sp.rounded())
        let size = pageSize

        switch paperTemplate {
        case .blank:
            return "Boş çalışma alanı (\(Int(size.width))×\(Int(size.height)) pt)"
        case .lined:
            let usableH = max(size.height - 132, sp)
            let rows = max(Int(floor(usableH / sp)) + 1, 1)
            return "\(ptInt) pt • ~\(rows) satır"
        case .grid:
            let usableW = max(size.width - 48, sp)
            let usableH = max(size.height - 48, sp)
            let cols = max(Int(floor(usableW / sp)), 1)
            let rows = max(Int(floor(usableH / sp)), 1)
            return "\(ptInt) pt • \(cols)×\(rows) kare"
        case .dotted:
            let usableW = max(size.width - 56, sp)
            let usableH = max(size.height - 56, sp)
            let cols = max(Int(floor(usableW / sp)) + 1, 1)
            let rows = max(Int(floor(usableH / sp)) + 1, 1)
            return "\(ptInt) pt • \(cols)×\(rows) nokta"
        case .millimeter:
            let usableW = max(size.width - 48, sp)
            let usableH = max(size.height - 48, sp)
            let majorCols = max(Int(floor(usableW / sp)), 1)
            let majorRows = max(Int(floor(usableH / sp)), 1)
            return "\(ptInt) pt ana blok • \(majorCols)×\(majorRows) kare"
        case .cornell:
            let usableH = max(size.height - 252, sp)
            let rows = max(Int(floor(usableH / sp)), 1)
            return "\(ptInt) pt • ~\(rows) not satırı"
        }
    }
}
