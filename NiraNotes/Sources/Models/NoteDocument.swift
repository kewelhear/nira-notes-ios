import CoreGraphics
import Foundation

enum DocumentKind: String, Codable, Hashable, Sendable {
    case notebook
    case pdf

    var displayName: String {
        switch self {
        case .notebook: return "Defter"
        case .pdf: return "PDF"
        }
    }
}

struct NotebookPage: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var createdAt: Date
    /// Optional per-page style override ("Sadece Bu Sayfaya Uygula"); nil inherits the notebook's default style.
    var customStyle: PaperTemplateStyle?

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        customStyle: PaperTemplateStyle? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.customStyle = customStyle
    }

    enum CodingKeys: String, CodingKey {
        case id
        case createdAt
        case customStyle
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        customStyle = try container.decodeIfPresent(PaperTemplateStyle.self, forKey: .customStyle)
    }
}

struct NoteDocument: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var title: String
    var kind: DocumentKind
    var folderID: UUID?
    var isFavorite: Bool
    var createdAt: Date
    var updatedAt: Date

    // Notebook default configuration
    var paperColor: PaperColor
    var paperTemplate: PaperTemplate
    var pageSizePreset: PageSizePreset
    var pageOrientation: PageOrientation
    var templateSpacing: CGFloat
    var lineOpacity: PaperLineOpacity
    var pages: [NotebookPage]

    // PDF configuration
    var pdfFileName: String?
    var pdfPageCount: Int
    var pdfPageIDs: [UUID]
    var pdfRevision: Int
    var lastViewedPageIndex: Int

    // Incremented whenever thumbnail.jpg is regenerated so Library cards reload smoothly
    var thumbnailVersion: Int

    var pageCount: Int {
        switch kind {
        case .notebook:
            return max(pages.count, 1)
        case .pdf:
            if !pdfPageIDs.isEmpty {
                return pdfPageIDs.count
            }
            return max(pdfPageCount, 1)
        }
    }

    var defaultPaperStyle: PaperTemplateStyle {
        PaperTemplateStyle(
            paperColor: paperColor,
            paperTemplate: paperTemplate,
            pageSizePreset: pageSizePreset,
            pageOrientation: pageOrientation,
            templateSpacing: templateSpacing,
            lineOpacity: lineOpacity
        )
    }

    func effectiveStyle(for page: NotebookPage) -> PaperTemplateStyle {
        page.customStyle ?? defaultPaperStyle
    }

    func effectiveStyle(forPageID pageID: UUID) -> PaperTemplateStyle {
        if let page = pages.first(where: { $0.id == pageID }) {
            return effectiveStyle(for: page)
        }
        return defaultPaperStyle
    }

    func effectivePageSize(for page: NotebookPage) -> CGSize {
        effectiveStyle(for: page).pageSize
    }

    init(
        id: UUID = UUID(),
        title: String,
        kind: DocumentKind,
        folderID: UUID? = nil,
        isFavorite: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        paperColor: PaperColor = .white,
        paperTemplate: PaperTemplate = .lined,
        pageSizePreset: PageSizePreset = .a4,
        pageOrientation: PageOrientation = .portrait,
        templateSpacing: CGFloat = PaperTemplateStyle.defaultSpacing,
        lineOpacity: PaperLineOpacity = .medium,
        pages: [NotebookPage] = [NotebookPage()],
        pdfFileName: String? = nil,
        pdfPageCount: Int = 1,
        pdfPageIDs: [UUID] = [],
        pdfRevision: Int = 0,
        lastViewedPageIndex: Int = 0,
        thumbnailVersion: Int = 0
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.folderID = folderID
        self.isFavorite = isFavorite
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.paperColor = paperColor
        self.paperTemplate = paperTemplate
        self.pageSizePreset = pageSizePreset
        self.pageOrientation = pageOrientation
        self.templateSpacing = min(max(templateSpacing, PaperTemplateStyle.minSpacing), PaperTemplateStyle.maxSpacing)
        self.lineOpacity = lineOpacity
        self.pages = pages
        self.pdfFileName = pdfFileName
        self.pdfPageCount = pdfPageCount
        self.pdfPageIDs = pdfPageIDs
        self.pdfRevision = pdfRevision
        self.lastViewedPageIndex = lastViewedPageIndex
        self.thumbnailVersion = thumbnailVersion
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case kind
        case folderID
        case isFavorite
        case createdAt
        case updatedAt
        case paperColor
        case paperTemplate
        case pageSizePreset
        case pageOrientation
        case templateSpacing
        case lineOpacity
        case pages
        case pdfFileName
        case pdfPageCount
        case pdfPageIDs
        case pdfRevision
        case lastViewedPageIndex
        case thumbnailVersion
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        kind = try c.decode(DocumentKind.self, forKey: .kind)
        folderID = try c.decodeIfPresent(UUID.self, forKey: .folderID)
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()

        paperColor = try c.decodeIfPresent(PaperColor.self, forKey: .paperColor) ?? .white
        paperTemplate = try c.decodeIfPresent(PaperTemplate.self, forKey: .paperTemplate) ?? .lined
        pageSizePreset = try c.decodeIfPresent(PageSizePreset.self, forKey: .pageSizePreset) ?? .a4
        pageOrientation = try c.decodeIfPresent(PageOrientation.self, forKey: .pageOrientation) ?? .portrait
        let decodedSpacing = try c.decodeIfPresent(CGFloat.self, forKey: .templateSpacing) ?? PaperTemplateStyle.defaultSpacing
        templateSpacing = min(max(decodedSpacing, PaperTemplateStyle.minSpacing), PaperTemplateStyle.maxSpacing)
        lineOpacity = try c.decodeIfPresent(PaperLineOpacity.self, forKey: .lineOpacity) ?? .medium
        pages = try c.decodeIfPresent([NotebookPage].self, forKey: .pages) ?? [NotebookPage()]

        pdfFileName = try c.decodeIfPresent(String.self, forKey: .pdfFileName)
        pdfPageCount = try c.decodeIfPresent(Int.self, forKey: .pdfPageCount) ?? 1
        pdfPageIDs = try c.decodeIfPresent([UUID].self, forKey: .pdfPageIDs) ?? []
        pdfRevision = try c.decodeIfPresent(Int.self, forKey: .pdfRevision) ?? 0
        lastViewedPageIndex = try c.decodeIfPresent(Int.self, forKey: .lastViewedPageIndex) ?? 0
        thumbnailVersion = try c.decodeIfPresent(Int.self, forKey: .thumbnailVersion) ?? 0
    }
}
