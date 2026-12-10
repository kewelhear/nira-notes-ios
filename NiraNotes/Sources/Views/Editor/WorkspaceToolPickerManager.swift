import Observation
import PencilKit
import SwiftUI
import UIKit

enum EditorPaneSlot: String, Hashable, Identifiable, Sendable {
    case primary
    case secondary

    var id: String { rawValue }
}

enum ToolCategory: String, CaseIterable, Identifiable, Sendable {
    case writing
    case specialLines
    case artAndMarkup
    case editing

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .writing: return "Yazı Kalemleri"
        case .specialLines: return "Özel Çizgi Kalemleri"
        case .artAndMarkup: return "Sanat & İşaretleme"
        case .editing: return "Düzenleme"
        }
    }

    var systemImage: String {
        switch self {
        case .writing: return "pencil.and.outline"
        case .specialLines: return "line.3.horizontal.decrease"
        case .artAndMarkup: return "paintpalette"
        case .editing: return "eraser"
        }
    }

    var tools: [DrawingToolKind] {
        switch self {
        case .writing:
            return [.ballpoint, .fountain, .fineliner, .calligraphy, .pencil]
        case .specialLines:
            return [.dashedPen, .dottedPen, .doubleLinePen]
        case .artAndMarkup:
            return [.highlighter, .crayon, .watercolor, .laserPointer]
        case .editing:
            return [.eraser, .lasso]
        }
    }
}

enum DrawingToolKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case ballpoint
    case fountain
    case fineliner
    case calligraphy
    case pencil
    case dashedPen
    case dottedPen
    case doubleLinePen
    case highlighter
    case crayon
    case watercolor
    case laserPointer
    case eraser
    case lasso

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ballpoint: return "Tükenmez"
        case .fountain: return "Dolma Kalem"
        case .fineliner: return "Teknik (Fineliner)"
        case .calligraphy: return "Kaligrafi"
        case .pencil: return "Kurşun Kalem"
        case .dashedPen: return "Kesikli Çizgi"
        case .dottedPen: return "Noktalı Çizgi"
        case .doubleLinePen: return "Çift Çizgi"
        case .highlighter: return "Fosforlu Kalem"
        case .crayon: return "Pastel Boya"
        case .watercolor: return "Fırça / Suluboya"
        case .laserPointer: return "Lazer İşaretçi"
        case .eraser: return "Silgi"
        case .lasso: return "Kement"
        }
    }

    var shortDescription: String {
        switch self {
        case .ballpoint: return "Sabit kalınlık, net günlük yazı"
        case .fountain: return "Basınca ve eğime duyarlı akıcı uç"
        case .fineliner: return "Çok ince ve keskin teknik çizim"
        case .calligraphy: return "Geniş açılı estetik kaligrafi ucu"
        case .pencil: return "Doğal grafit dokusu ve gölgeleme"
        case .dashedPen: return "Otomatik eşit aralıklı kesikli çizgi"
        case .dottedPen: return "Otomatik düzgün aralıklı noktalı çizgi"
        case .doubleLinePen: return "Paralel çift çizgi ve alt çizme vurgusu"
        case .highlighter: return "Yarı saydam metin işaretleme"
        case .crayon: return "Dokulu mum boya ve eskiz"
        case .watercolor: return "Yumuşak geçişli suluboya fırçası"
        case .laserPointer: return "1.5 sn sonra solup kaybolan işaretçi"
        case .eraser: return "Nesne veya piksel bazlı silme"
        case .lasso: return "Çizimleri seçme ve taşıma"
        }
    }

    var isInkingTool: Bool {
        switch self {
        case .ballpoint, .fountain, .fineliner, .calligraphy, .pencil,
             .dashedPen, .dottedPen, .doubleLinePen,
             .highlighter, .crayon, .watercolor, .laserPointer:
            return true
        case .eraser, .lasso:
            return false
        }
    }

    var supportsDrawAndHold: Bool {
        switch self {
        case .ballpoint, .fountain, .fineliner, .calligraphy, .pencil,
             .dashedPen, .dottedPen, .doubleLinePen,
             .highlighter, .crayon, .watercolor:
            return true
        case .laserPointer, .eraser, .lasso:
            return false
        }
    }

    var inkType: PKInkingTool.InkType? {
        switch self {
        case .ballpoint: return .monoline
        case .fountain: return .fountainPen
        case .fineliner: return .pen
        case .calligraphy: return .fountainPen
        case .pencil: return .pencil
        case .dashedPen: return .monoline
        case .dottedPen: return .monoline
        case .doubleLinePen: return .monoline
        case .highlighter: return .marker
        case .crayon: return .crayon
        case .watercolor: return .watercolor
        case .laserPointer: return .monoline
        case .eraser, .lasso: return nil
        }
    }

    var widthRange: ClosedRange<CGFloat> {
        switch self {
        case .ballpoint: return 0.2...24.0
        case .fountain: return 0.4...24.0
        case .fineliner: return 0.2...24.0
        case .calligraphy: return 1.0...28.0
        case .pencil: return 0.4...24.0
        case .dashedPen: return 0.4...20.0
        case .dottedPen: return 0.5...20.0
        case .doubleLinePen: return 0.4...14.0
        case .highlighter: return 6.0...44.0
        case .crayon: return 2.0...32.0
        case .watercolor: return 4.0...44.0
        case .laserPointer: return 2.0...16.0
        case .eraser: return 4.0...56.0
        case .lasso: return 1.0...1.0
        }
    }

    var widthPresets: [CGFloat] {
        switch self {
        case .ballpoint: return [0.3, 0.7, 1.5, 3.5, 8.0]
        case .fountain: return [0.5, 1.2, 2.5, 5.0, 10.0]
        case .fineliner: return [0.3, 0.7, 1.5, 3.5, 8.0]
        case .calligraphy: return [1.5, 4.0, 7.5, 13.0, 20.0]
        case .pencil: return [0.5, 1.2, 2.5, 5.0, 10.0]
        case .dashedPen: return [0.5, 1.2, 2.5, 5.0, 10.0]
        case .dottedPen: return [0.6, 1.5, 3.0, 6.0, 12.0]
        case .doubleLinePen: return [0.5, 1.0, 2.0, 4.0, 7.0]
        case .highlighter: return [8.0, 14.0, 20.0, 28.0, 38.0]
        case .crayon: return [3.0, 6.0, 11.0, 18.0, 26.0]
        case .watercolor: return [5.0, 10.0, 18.0, 28.0, 38.0]
        case .laserPointer: return [3.0, 5.0, 8.0, 12.0]
        case .eraser: return [6.0, 14.0, 26.0, 42.0]
        case .lasso: return []
        }
    }

    var defaultWidth: CGFloat {
        switch self {
        case .ballpoint: return 1.5
        case .fountain: return 2.5
        case .fineliner: return 0.7
        case .calligraphy: return 7.5
        case .pencil: return 2.5
        case .dashedPen: return 2.5
        case .dottedPen: return 3.0
        case .doubleLinePen: return 1.8
        case .highlighter: return 18.0
        case .crayon: return 10.0
        case .watercolor: return 14.0
        case .laserPointer: return 6.0
        case .eraser: return 16.0
        case .lasso: return 1.0
        }
    }

    /// Maps logical pen width to a normalized `0...1` logarithmic slider position
    /// so ultra-fine adjustments (`0.2 – 2.5 pt`) occupy generous slider travel.
    func sliderPosition(for width: CGFloat) -> CGFloat {
        let lo = max(Double(widthRange.lowerBound), 0.05)
        let hi = max(Double(widthRange.upperBound), lo + 0.01)
        let clamped = min(max(Double(width), lo), hi)
        return CGFloat(log(clamped / lo) / log(hi / lo))
    }

    /// Inverse logarithmic mapping from normalized `0...1` slider position to logical width in `pt`.
    func width(forSliderPosition position: CGFloat) -> CGFloat {
        let lo = max(Double(widthRange.lowerBound), 0.05)
        let hi = max(Double(widthRange.upperBound), lo + 0.01)
        let t = min(max(Double(position), 0.0), 1.0)
        let raw = lo * pow(hi / lo, t)
        let snapped: Double
        if raw < 1.0 {
            snapped = (raw * 20.0).rounded() / 20.0
        } else if raw < 5.0 {
            snapped = (raw * 10.0).rounded() / 10.0
        } else {
            snapped = (raw * 2.0).rounded() / 2.0
        }
        return min(max(CGFloat(snapped), widthRange.lowerBound), widthRange.upperBound)
    }

    static func formattedWidth(_ width: CGFloat) -> String {
        if width < 1.0 {
            let hundredths = Int((width * 100).rounded()) % 10
            return hundredths == 0 ? String(format: "%.1f", width) : String(format: "%.2f", width)
        }
        return String(format: "%.1f", width)
    }

    var defaultOpacity: CGFloat {
        switch self {
        case .highlighter: return 0.38
        case .watercolor: return 0.72
        case .laserPointer: return 0.92
        default: return 1.0
        }
    }

    static let defaultPinnedTools: [DrawingToolKind] = [
        .ballpoint,
        .fountain,
        .pencil,
        .highlighter,
        .dashedPen,
        .eraser,
        .lasso
    ]
}

enum EraserMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case vector
    case bitmap

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .vector: return "Nesne Silgisi"
        case .bitmap: return "Piksel Silgisi"
        }
    }

    var subtitle: String {
        switch self {
        case .vector: return "Dokunulan çizginin tamamını siler"
        case .bitmap: return "Yalnızca temas edilen alanı siler"
        }
    }

    var pkEraserType: PKEraserTool.EraserType {
        switch self {
        case .vector: return .vector
        case .bitmap: return .bitmap
        }
    }
}

struct PenColorPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let uiColor: UIColor

    var swiftUIColor: Color {
        Color(uiColor: uiColor)
    }

    static let standardPenPalette: [PenColorPreset] = [
        PenColorPreset(id: "black", name: "Siyah", uiColor: UIColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1.0)),
        PenColorPreset(id: "navy", name: "Koyu Lacivert", uiColor: UIColor(red: 0.11, green: 0.22, blue: 0.49, alpha: 1.0)),
        PenColorPreset(id: "red", name: "Kırmızı", uiColor: UIColor(red: 0.84, green: 0.16, blue: 0.18, alpha: 1.0)),
        PenColorPreset(id: "green", name: "Yeşil", uiColor: UIColor(red: 0.11, green: 0.52, blue: 0.30, alpha: 1.0)),
        PenColorPreset(id: "orange", name: "Turuncu", uiColor: UIColor(red: 0.90, green: 0.42, blue: 0.08, alpha: 1.0)),
        PenColorPreset(id: "purple", name: "Mor", uiColor: UIColor(red: 0.45, green: 0.20, blue: 0.82, alpha: 1.0))
    ]

    static let highlighterPalette: [PenColorPreset] = [
        PenColorPreset(id: "hl_yellow", name: "Sarı", uiColor: UIColor(red: 1.00, green: 0.88, blue: 0.18, alpha: 1.0)),
        PenColorPreset(id: "hl_pink", name: "Pembe", uiColor: UIColor(red: 1.00, green: 0.44, blue: 0.65, alpha: 1.0)),
        PenColorPreset(id: "hl_green", name: "Yeşil", uiColor: UIColor(red: 0.34, green: 0.88, blue: 0.48, alpha: 1.0)),
        PenColorPreset(id: "hl_blue", name: "Mavi", uiColor: UIColor(red: 0.30, green: 0.68, blue: 1.00, alpha: 1.0)),
        PenColorPreset(id: "hl_orange", name: "Turuncu", uiColor: UIColor(red: 1.00, green: 0.62, blue: 0.24, alpha: 1.0))
    ]
}

private final class WeakCanvasBox {
    weak var canvas: PKCanvasView?
    var widthScale: CGFloat

    init(_ canvas: PKCanvasView, widthScale: CGFloat = 1.0) {
        self.canvas = canvas
        self.widthScale = widthScale
    }
}

/// Manages Nira Notes' embedded icon-first custom drawing toolbar & categorized tool library
/// across single-pane and Split View editors without using Apple's floating `PKToolPicker`.
@MainActor
@Observable
final class WorkspaceToolPickerManager {
    var activePane: EditorPaneSlot = .primary

    /// Controls visibility of the embedded Custom Drawing Bar.
    var isToolPickerVisible: Bool = true {
        didSet {
            persistPreferencesIfReady()
        }
    }

    /// True while the regional screenshot / snipping overlay is active over the current pane.
    var isScreenshotModeActive: Bool = false

    /// User-customizable list of tools pinned to the quick top bar.
    var pinnedTools: [DrawingToolKind] = DrawingToolKind.defaultPinnedTools {
        didSet {
            persistPreferencesIfReady()
        }
    }

    var selectedTool: DrawingToolKind = .ballpoint {
        didSet {
            if isScreenshotModeActive {
                isScreenshotModeActive = false
            }
            if oldValue != selectedTool {
                previousTool = oldValue
            }
            if selectedTool != .eraser {
                previousNonEraserTool = selectedTool
            }
            applyCurrentToolToAllCanvases()
            persistPreferencesIfReady()
        }
    }

    var previousTool: DrawingToolKind = .fountain
    var previousNonEraserTool: DrawingToolKind = .ballpoint

    /// Straight-line lock option for the Highlighter tool.
    var highlighterStraightLineLock: Bool = false {
        didSet {
            persistPreferencesIfReady()
        }
    }

    /// Synced from AppSettingsStore
    var pencilDoubleTapAction: PencilDoubleTapAction = .switchToEraser
    var drawAndHoldEnabled: Bool = true

    var eraserMode: EraserMode = .vector {
        didSet {
            applyCurrentToolToAllCanvases()
            persistPreferencesIfReady()
        }
    }

    var eraserWidth: CGFloat = DrawingToolKind.eraser.defaultWidth {
        didSet {
            applyCurrentToolToAllCanvases()
            persistPreferencesIfReady()
        }
    }

    /// Up to 4 recently picked custom colors persisted across sessions.
    var recentCustomColors: [CodableRGBA] = []

    private var toolWidths: [DrawingToolKind: CGFloat] = [
        .ballpoint: DrawingToolKind.ballpoint.defaultWidth,
        .fountain: DrawingToolKind.fountain.defaultWidth,
        .fineliner: DrawingToolKind.fineliner.defaultWidth,
        .calligraphy: DrawingToolKind.calligraphy.defaultWidth,
        .pencil: DrawingToolKind.pencil.defaultWidth,
        .dashedPen: DrawingToolKind.dashedPen.defaultWidth,
        .dottedPen: DrawingToolKind.dottedPen.defaultWidth,
        .doubleLinePen: DrawingToolKind.doubleLinePen.defaultWidth,
        .highlighter: DrawingToolKind.highlighter.defaultWidth,
        .crayon: DrawingToolKind.crayon.defaultWidth,
        .watercolor: DrawingToolKind.watercolor.defaultWidth,
        .laserPointer: DrawingToolKind.laserPointer.defaultWidth
    ]

    private var toolOpacities: [DrawingToolKind: CGFloat] = [
        .ballpoint: 1.0,
        .fountain: 1.0,
        .fineliner: 1.0,
        .calligraphy: 1.0,
        .pencil: 1.0,
        .dashedPen: 1.0,
        .dottedPen: 1.0,
        .doubleLinePen: 1.0,
        .highlighter: 0.38,
        .crayon: 1.0,
        .watercolor: 0.72,
        .laserPointer: 0.92
    ]

    private var toolColors: [DrawingToolKind: UIColor] = [
        .ballpoint: PenColorPreset.standardPenPalette[0].uiColor,
        .fountain: PenColorPreset.standardPenPalette[1].uiColor,
        .fineliner: PenColorPreset.standardPenPalette[0].uiColor,
        .calligraphy: PenColorPreset.standardPenPalette[5].uiColor,
        .pencil: UIColor(red: 0.22, green: 0.23, blue: 0.26, alpha: 1.0),
        .dashedPen: PenColorPreset.standardPenPalette[1].uiColor,
        .dottedPen: PenColorPreset.standardPenPalette[3].uiColor,
        .doubleLinePen: PenColorPreset.standardPenPalette[2].uiColor,
        .highlighter: PenColorPreset.highlighterPalette[0].uiColor,
        .crayon: PenColorPreset.standardPenPalette[4].uiColor,
        .watercolor: PenColorPreset.standardPenPalette[5].uiColor,
        .laserPointer: UIColor(red: 0.96, green: 0.16, blue: 0.20, alpha: 1.0)
    ]

    // Active pane undo/redo reflection for the embedded drawing bar
    var canUndoActivePane: Bool = false
    var canRedoActivePane: Bool = false

    @ObservationIgnored private var isRestoringPreferences: Bool = true
    @ObservationIgnored private var registeredCanvases: [ObjectIdentifier: WeakCanvasBox] = [:]
    @ObservationIgnored private weak var focusedCanvas: PKCanvasView?
    @ObservationIgnored private var paneUndoHandlers: [EditorPaneSlot: () -> Void] = [:]
    @ObservationIgnored private var paneRedoHandlers: [EditorPaneSlot: () -> Void] = [:]
    @ObservationIgnored private var paneInsertImageHandlers: [EditorPaneSlot: ([UIImage]) -> Void] = [:]
    @ObservationIgnored var onRequestInsertMedia: ((MediaInsertSource) -> Void)?

    init() {
        isRestoringPreferences = true
        if let saved = ToolPreferencesStore.load() {
            if !saved.pinnedTools.isEmpty {
                self.pinnedTools = saved.pinnedTools
            }
            self.isToolPickerVisible = saved.isToolPickerVisible
            self.selectedTool = saved.selectedTool
            self.previousTool = saved.previousTool
            self.previousNonEraserTool = saved.previousNonEraserTool == .eraser ? .ballpoint : saved.previousNonEraserTool
            self.eraserMode = saved.eraserMode
            let eraserRange = DrawingToolKind.eraser.widthRange
            self.eraserWidth = min(max(saved.eraserWidth, eraserRange.lowerBound), eraserRange.upperBound)
            self.highlighterStraightLineLock = saved.highlighterStraightLineLock
            self.recentCustomColors = saved.recentCustomColors

            for (rawKey, rawWidth) in saved.toolWidths {
                if let tool = DrawingToolKind(rawValue: rawKey), tool.isInkingTool {
                    let r = tool.widthRange
                    self.toolWidths[tool] = min(max(rawWidth, r.lowerBound), r.upperBound)
                }
            }
            for (rawKey, rawOpacity) in saved.toolOpacities {
                if let tool = DrawingToolKind(rawValue: rawKey), tool.isInkingTool {
                    self.toolOpacities[tool] = min(max(rawOpacity, 0.15), 1.0)
                }
            }
            for (rawKey, rgba) in saved.toolColors {
                if let tool = DrawingToolKind(rawValue: rawKey), tool.isInkingTool {
                    self.toolColors[tool] = rgba.uiColor
                }
            }
        } else if let legacyPinned = ToolPreferencesStore.loadLegacyPinnedTools() {
            self.pinnedTools = legacyPinned
        }
        isRestoringPreferences = false
    }

    private func persistPreferencesIfReady() {
        guard !isRestoringPreferences else { return }

        var widthsDict: [String: CGFloat] = [:]
        for (tool, w) in toolWidths {
            widthsDict[tool.rawValue] = w
        }
        var opacitiesDict: [String: CGFloat] = [:]
        for (tool, o) in toolOpacities {
            opacitiesDict[tool.rawValue] = o
        }
        var colorsDict: [String: CodableRGBA] = [:]
        for (tool, c) in toolColors {
            colorsDict[tool.rawValue] = CodableRGBA(uiColor: c)
        }

        let snapshot = ToolPreferencesSnapshot(
            selectedTool: selectedTool,
            previousTool: previousTool,
            previousNonEraserTool: previousNonEraserTool,
            pinnedTools: pinnedTools,
            isToolPickerVisible: isToolPickerVisible,
            eraserMode: eraserMode,
            eraserWidth: eraserWidth,
            highlighterStraightLineLock: highlighterStraightLineLock,
            toolWidths: widthsDict,
            toolOpacities: opacitiesDict,
            toolColors: colorsDict,
            recentCustomColors: recentCustomColors
        )
        ToolPreferencesStore.save(snapshot)
    }

    // MARK: - Screenshot / Snipping Tool Mode

    func toggleScreenshotMode() {
        isScreenshotModeActive.toggle()
    }

    func exitScreenshotMode() {
        guard isScreenshotModeActive else { return }
        isScreenshotModeActive = false
    }

    // MARK: - Top Bar Pinning

    /// Tools currently displayed in the quick top bar (pinned tools, plus the active tool if unpinned).
    var visibleToolbarTools: [DrawingToolKind] {
        var list = pinnedTools
        if !list.contains(selectedTool) {
            list.append(selectedTool)
        }
        return list
    }

    func isPinned(_ tool: DrawingToolKind) -> Bool {
        pinnedTools.contains(tool)
    }

    func togglePin(_ tool: DrawingToolKind) {
        if let idx = pinnedTools.firstIndex(of: tool) {
            // Always keep at least 2 tools pinned in the top bar
            guard pinnedTools.count > 2 else { return }
            pinnedTools.remove(at: idx)
        } else {
            pinnedTools.append(tool)
        }
    }

    // MARK: - Width, Opacity & Color

    var currentWidth: CGFloat {
        width(for: selectedTool)
    }

    func width(for tool: DrawingToolKind) -> CGFloat {
        if tool == .eraser {
            return eraserWidth
        }
        return toolWidths[tool] ?? tool.defaultWidth
    }

    func setCurrentWidth(_ newWidth: CGFloat) {
        setWidth(newWidth, for: selectedTool)
    }

    func setWidth(_ newWidth: CGFloat, for tool: DrawingToolKind) {
        let range = tool.widthRange
        let clamped = min(max(newWidth, range.lowerBound), range.upperBound)
        if tool == .eraser {
            if abs(eraserWidth - clamped) > 0.005 {
                eraserWidth = clamped
            }
        } else if tool.isInkingTool {
            if abs((toolWidths[tool] ?? tool.defaultWidth) - clamped) > 0.005 {
                toolWidths[tool] = clamped
                if selectedTool == tool {
                    applyCurrentToolToAllCanvases()
                }
                persistPreferencesIfReady()
            }
        }
    }

    var currentOpacity: CGFloat {
        opacity(for: selectedTool)
    }

    func opacity(for tool: DrawingToolKind) -> CGFloat {
        toolOpacities[tool] ?? tool.defaultOpacity
    }

    func setCurrentOpacity(_ newOpacity: CGFloat) {
        setOpacity(newOpacity, for: selectedTool)
    }

    func setOpacity(_ newOpacity: CGFloat, for tool: DrawingToolKind) {
        guard tool.isInkingTool else { return }
        let clamped = min(max(newOpacity, 0.15), 1.0)
        if abs((toolOpacities[tool] ?? tool.defaultOpacity) - clamped) > 0.005 {
            toolOpacities[tool] = clamped
            if selectedTool == tool {
                applyCurrentToolToAllCanvases()
            }
            persistPreferencesIfReady()
        }
    }

    var currentUIColor: UIColor {
        toolColors[selectedTool] ?? PenColorPreset.standardPenPalette[0].uiColor
    }

    var currentSwiftUIColor: Color {
        Color(uiColor: currentUIColor)
    }

    func setCurrentColor(_ uiColor: UIColor, recordCustomPalette: Bool = false) {
        guard selectedTool.isInkingTool else { return }
        toolColors[selectedTool] = uiColor
        if recordCustomPalette {
            let rgba = CodableRGBA(uiColor: uiColor)
            recentCustomColors.removeAll { existing in
                abs(existing.red - rgba.red) < 0.02
                    && abs(existing.green - rgba.green) < 0.02
                    && abs(existing.blue - rgba.blue) < 0.02
            }
            recentCustomColors.insert(rgba, at: 0)
            if recentCustomColors.count > 4 {
                recentCustomColors = Array(recentCustomColors.prefix(4))
            }
        }
        applyCurrentToolToAllCanvases()
        persistPreferencesIfReady()
    }

    func setCurrentColor(_ swiftUIColor: Color, recordCustomPalette: Bool = false) {
        setCurrentColor(UIColor(swiftUIColor), recordCustomPalette: recordCustomPalette)
    }

    func color(for tool: DrawingToolKind) -> Color {
        Color(uiColor: toolColors[tool] ?? PenColorPreset.standardPenPalette[0].uiColor)
    }

    func uiColor(for tool: DrawingToolKind) -> UIColor {
        toolColors[tool] ?? PenColorPreset.standardPenPalette[0].uiColor
    }

    var currentPKTool: PKTool {
        pkTool(forWidthScale: 1.0)
    }

    func pkTool(forWidthScale widthScale: CGFloat) -> PKTool {
        let safeScale = min(max(widthScale, 0.20), 4.0)
        let alpha = opacity(for: selectedTool)

        switch selectedTool {
        case .ballpoint, .fountain, .fineliner, .calligraphy, .pencil,
             .crayon, .dashedPen, .dottedPen, .doubleLinePen:
            let inkType = selectedTool.inkType ?? .monoline
            let rawWidth = (toolWidths[selectedTool] ?? selectedTool.defaultWidth) * safeScale
            // Preserve true ultra-fine strokes (e.g. 0.2 pt * 2.5x = 0.50 in supersampled space)
            // without artificially clamping upward to 1.0 pt while honoring PencilKit's upper limit.
            let minEffective = min(0.2 * safeScale, inkType.validWidthRange.lowerBound)
            let clamped = min(max(rawWidth, minEffective), inkType.validWidthRange.upperBound)
            let colored = (toolColors[selectedTool] ?? .black).withAlphaComponent(alpha)
            return PKInkingTool(inkType, color: colored, width: clamped)

        case .watercolor:
            let inkType = PKInkingTool.InkType.watercolor
            let rawWidth = (toolWidths[.watercolor] ?? DrawingToolKind.watercolor.defaultWidth) * safeScale
            let clamped = min(max(rawWidth, 2.0), inkType.validWidthRange.upperBound)
            let baseColor = toolColors[.watercolor] ?? PenColorPreset.standardPenPalette[5].uiColor
            return PKInkingTool(inkType, color: baseColor.withAlphaComponent(alpha), width: clamped)

        case .highlighter:
            let inkType = PKInkingTool.InkType.marker
            let rawWidth = (toolWidths[.highlighter] ?? DrawingToolKind.highlighter.defaultWidth) * safeScale
            let clamped = min(max(rawWidth, 2.0), inkType.validWidthRange.upperBound)
            let baseColor = toolColors[.highlighter] ?? PenColorPreset.highlighterPalette[0].uiColor
            return PKInkingTool(inkType, color: baseColor.withAlphaComponent(alpha), width: clamped)

        case .laserPointer:
            let inkType = PKInkingTool.InkType.monoline
            let rawWidth = (toolWidths[.laserPointer] ?? DrawingToolKind.laserPointer.defaultWidth) * safeScale
            let clamped = min(max(rawWidth, 2.0), inkType.validWidthRange.upperBound)
            let baseColor = toolColors[.laserPointer] ?? UIColor(red: 0.96, green: 0.16, blue: 0.20, alpha: 1.0)
            return PKInkingTool(inkType, color: baseColor.withAlphaComponent(alpha), width: clamped)

        case .eraser:
            let scaledEraserWidth = min(max(eraserWidth * safeScale, 2.0), 160.0)
            return PKEraserTool(eraserMode.pkEraserType, width: scaledEraserWidth)

        case .lasso:
            return PKLassoTool()
        }
    }

    // MARK: - Apple Pencil Double Tap

    @ObservationIgnored
    private var lastDoubleTapTimestamp: CFTimeInterval = 0

    func handlePencilDoubleTap() {
        let now = CACurrentMediaTime()
        guard now - lastDoubleTapTimestamp >= 0.15 else { return }
        lastDoubleTapTimestamp = now

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch self.pencilDoubleTapAction {
            case .disabled:
                return
            case .switchToEraser:
                if self.selectedTool != .eraser {
                    self.previousNonEraserTool = self.selectedTool
                    self.selectedTool = .eraser
                } else {
                    let restoredTool = self.previousNonEraserTool == .eraser ? .ballpoint : self.previousNonEraserTool
                    self.selectedTool = restoredTool
                }
            case .switchToLastTool:
                let target = self.previousTool
                self.selectedTool = target
            }
        }
    }

    // MARK: - Canvas Registration & Focus

    func registerCanvas(_ canvas: PKCanvasView, widthScale: CGFloat = NiraCanvasScale.multiplier) {
        cleanupDeadCanvases()
        let key = ObjectIdentifier(canvas)
        if let existing = registeredCanvases[key] {
            if abs(existing.widthScale - widthScale) > 0.02 {
                existing.widthScale = widthScale
                canvas.tool = pkTool(forWidthScale: widthScale)
            }
            return
        }
        registeredCanvases[key] = WeakCanvasBox(canvas, widthScale: widthScale)
        canvas.tool = pkTool(forWidthScale: widthScale)
    }

    func updateWidthScale(_ widthScale: CGFloat, for canvas: PKCanvasView) {
        let key = ObjectIdentifier(canvas)
        if let existing = registeredCanvases[key] {
            if abs(existing.widthScale - widthScale) > 0.02 {
                existing.widthScale = widthScale
                canvas.tool = pkTool(forWidthScale: widthScale)
            }
        } else {
            registerCanvas(canvas, widthScale: widthScale)
        }
    }

    func unregisterCanvas(_ canvas: PKCanvasView) {
        registeredCanvases.removeValue(forKey: ObjectIdentifier(canvas))
        if focusedCanvas === canvas {
            focusedCanvas = nil
            refreshActiveUndoState()
        }
    }

    func focus(canvas: PKCanvasView, in pane: EditorPaneSlot) {
        let key = ObjectIdentifier(canvas)
        if registeredCanvases[key] == nil {
            registerCanvas(canvas, widthScale: NiraCanvasScale.multiplier)
        }

        if focusedCanvas === canvas && activePane == pane {
            return
        }

        focusedCanvas = canvas
        let needsPaneUpdate = (activePane != pane)
        let newUndo = canvas.undoManager?.canUndo ?? false
        let newRedo = canvas.undoManager?.canRedo ?? false

        if needsPaneUpdate || canUndoActivePane != newUndo || canRedoActivePane != newRedo {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.activePane != pane {
                    self.activePane = pane
                }
                if self.canUndoActivePane != newUndo {
                    self.canUndoActivePane = newUndo
                }
                if self.canRedoActivePane != newRedo {
                    self.canRedoActivePane = newRedo
                }
            }
        }
    }

    func registerUndoRedoHandlers(
        for pane: EditorPaneSlot,
        undo: @escaping () -> Void,
        redo: @escaping () -> Void
    ) {
        paneUndoHandlers[pane] = undo
        paneRedoHandlers[pane] = redo
    }

    func registerInsertImagesHandler(
        for pane: EditorPaneSlot,
        handler: @escaping ([UIImage]) -> Void
    ) {
        paneInsertImageHandlers[pane] = handler
    }

    func requestInsertMedia(_ source: MediaInsertSource) {
        onRequestInsertMedia?(source)
    }

    @discardableResult
    func insertImagesIntoActivePane(_ images: [UIImage]) -> Bool {
        guard !images.isEmpty else { return false }
        if let handler = paneInsertImageHandlers[activePane] ?? paneInsertImageHandlers[.primary] {
            handler(images)
            return true
        }
        return false
    }

    func updateUndoState(for pane: EditorPaneSlot, canUndo: Bool, canRedo: Bool) {
        guard activePane == pane else { return }
        guard canUndoActivePane != canUndo || canRedoActivePane != canRedo else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.activePane == pane else { return }
            if self.canUndoActivePane != canUndo {
                self.canUndoActivePane = canUndo
            }
            if self.canRedoActivePane != canRedo {
                self.canRedoActivePane = canRedo
            }
        }
    }

    func undoActivePane() {
        if let handler = paneUndoHandlers[activePane] {
            handler()
        } else {
            focusedCanvas?.undoManager?.undo()
            refreshActiveUndoState()
        }
    }

    func redoActivePane() {
        if let handler = paneRedoHandlers[activePane] {
            handler()
        } else {
            focusedCanvas?.undoManager?.redo()
            refreshActiveUndoState()
        }
    }

    func hideAll() {
        focusedCanvas = nil
    }

    private func applyCurrentToolToAllCanvases() {
        cleanupDeadCanvases()
        for box in registeredCanvases.values {
            guard let canvas = box.canvas else { continue }
            canvas.tool = pkTool(forWidthScale: box.widthScale)
        }
    }

    private func refreshActiveUndoState() {
        let newUndo = focusedCanvas?.undoManager?.canUndo ?? false
        let newRedo = focusedCanvas?.undoManager?.canRedo ?? false
        guard canUndoActivePane != newUndo || canRedoActivePane != newRedo else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.canUndoActivePane != newUndo {
                self.canUndoActivePane = newUndo
            }
            if self.canRedoActivePane != newRedo {
                self.canRedoActivePane = newRedo
            }
        }
    }

    private func cleanupDeadCanvases() {
        registeredCanvases = registeredCanvases.filter { $0.value.canvas != nil }
    }
}

/// Passive touch observer that detects when a user interacts with a pane (finger or Apple Pencil)
/// without interfering with PencilKit drawing, scrolling, or pinch-to-zoom gestures.
final class PassiveFocusGestureRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let onTouchBegan: () -> Void

    init(onTouchBegan: @escaping () -> Void) {
        self.onTouchBegan = onTouchBegan
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        requiresExclusiveTouchType = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        onTouchBegan()
        state = .failed
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

/// Bridges Apple Pencil body double-tap (`UIPencilInteraction`) to `WorkspaceToolPickerManager`.
/// Uses exclusively the single modern iOS 17.5+/18 `pencilInteraction(_:didReceiveTap:)` entry point
/// with a 150 ms debounce guard so double-tap never double-fires and cancels itself.
@MainActor
final class PencilDoubleTapCoordinator: NSObject, @preconcurrency UIPencilInteractionDelegate {
    private let onDoubleTap: @MainActor () -> Void
    private var lastTapTimestamp: CFTimeInterval = 0
    private let debounceInterval: CFTimeInterval = 0.15

    init(onDoubleTap: @escaping @MainActor () -> Void) {
        self.onDoubleTap = onDoubleTap
        super.init()
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        let now = CACurrentMediaTime()
        guard now - lastTapTimestamp >= debounceInterval else { return }
        lastTapTimestamp = now
        onDoubleTap()
    }
}
