import SwiftUI

struct DocumentEditorContainerView: View {
    let document: NoteDocument
    @Bindable var store: LibraryStore
    let onClose: () -> Void

    var body: some View {
        switch document.kind {
        case .notebook:
            NotebookEditorView(
                documentID: document.id,
                store: store,
                onClose: onClose
            )
        case .pdf:
            PDFEditorView(
                documentID: document.id,
                store: store,
                onClose: onClose
            )
        }
    }
}
