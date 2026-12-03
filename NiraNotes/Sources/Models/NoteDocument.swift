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

    init(id: UUID = UUID(), createdAt: Date = Date()) {
        self.id = id
        self.createdAt = createdAt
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

    // Notebook configuration
    var paperColor: PaperColor
    var paperTemplate: PaperTemplate
    var pageOrientation: PageOrientation
    var pages: [NotebookPage]

    // PDF configuration
    var pdfFileName: String?
    var pdfPageCount: Int
    var lastViewedPageIndex: Int

    var pageCount: Int {
        switch kind {
        case .notebook:
            return max(pages.count, 1)
        case .pdf:
            return max(pdfPageCount, 1)
        }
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
        pageOrientation: PageOrientation = .portrait,
        pages: [NotebookPage] = [NotebookPage()],
        pdfFileName: String? = nil,
        pdfPageCount: Int = 1,
        lastViewedPageIndex: Int = 0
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
        self.pageOrientation = pageOrientation
        self.pages = pages
        self.pdfFileName = pdfFileName
        self.pdfPageCount = pdfPageCount
        self.lastViewedPageIndex = lastViewedPageIndex
    }
}
