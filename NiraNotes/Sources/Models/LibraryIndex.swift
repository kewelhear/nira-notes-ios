import Foundation

struct LibraryIndex: Codable, Sendable {
    var schemaVersion: Int
    var folders: [NoteFolder]
    var documents: [NoteDocument]

    init(
        schemaVersion: Int = 1,
        folders: [NoteFolder] = [],
        documents: [NoteDocument] = []
    ) {
        self.schemaVersion = schemaVersion
        self.folders = folders
        self.documents = documents
    }
}
