import Foundation

enum LibraryGridItem: Identifiable, Hashable, Sendable {
    case folder(NoteFolder)
    case document(NoteDocument)

    var id: String {
        switch self {
        case .folder(let folder):
            return Self.folderKey(folder.id)
        case .document(let document):
            return Self.documentKey(document.id)
        }
    }

    var title: String {
        switch self {
        case .folder(let folder): return folder.name
        case .document(let document): return document.title
        }
    }

    var sortUpdatedAt: Date {
        switch self {
        case .folder(let folder): return folder.createdAt
        case .document(let document): return document.updatedAt
        }
    }

    var sortCreatedAt: Date {
        switch self {
        case .folder(let folder): return folder.createdAt
        case .document(let document): return document.createdAt
        }
    }

    static func folderKey(_ id: UUID) -> String {
        "folder:\(id.uuidString)"
    }

    static func documentKey(_ id: UUID) -> String {
        "doc:\(id.uuidString)"
    }

    static func parseDocumentID(from key: String) -> UUID? {
        guard key.hasPrefix("doc:") else { return nil }
        return UUID(uuidString: String(key.dropFirst(4)))
    }

    static func parseFolderID(from key: String) -> UUID? {
        guard key.hasPrefix("folder:") else { return nil }
        return UUID(uuidString: String(key.dropFirst(7)))
    }
}

struct LibraryIndex: Codable, Sendable {
    var schemaVersion: Int
    var folders: [NoteFolder]
    var documents: [NoteDocument]
    var itemOrder: [String]

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case folders
        case documents
        case itemOrder
    }

    init(
        schemaVersion: Int = 2,
        folders: [NoteFolder] = [],
        documents: [NoteDocument] = [],
        itemOrder: [String] = []
    ) {
        self.schemaVersion = schemaVersion
        self.folders = folders
        self.documents = documents
        self.itemOrder = itemOrder
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.folders = try container.decodeIfPresent([NoteFolder].self, forKey: .folders) ?? []
        self.documents = try container.decodeIfPresent([NoteDocument].self, forKey: .documents) ?? []
        self.itemOrder = try container.decodeIfPresent([String].self, forKey: .itemOrder) ?? []
    }
}
