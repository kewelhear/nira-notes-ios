import SwiftUI

enum DocumentSortOrder: String, CaseIterable, Identifiable {
    case updatedDescending
    case titleAscending
    case createdDescending

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .updatedDescending: return "Son Düzenlenen"
        case .titleAscending: return "Ada Göre (A-Z)"
        case .createdDescending: return "Oluşturma Tarihi"
        }
    }
}

struct DocumentGridView: View {
    let title: String
    let documents: [NoteDocument]
    let store: LibraryStore
    @Binding var searchText: String
    @Binding var sortOrder: DocumentSortOrder
    let onOpenDocument: (NoteDocument) -> Void
    let onNewNotebook: () -> Void
    let onImportPDF: () -> Void

    @State private var documentToRename: NoteDocument?
    @State private var renameInput: String = ""
    @State private var documentToDelete: NoteDocument?

    private let gridColumns = [
        GridItem(.adaptive(minimum: 185, maximum: 230), spacing: 18)
    ]

    var body: some View {
        Group {
            if documents.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: 20) {
                        ForEach(documents) { document in
                            DocumentCardView(
                                document: document,
                                folder: store.folder(for: document.folderID),
                                store: store,
                                onOpen: {
                                    onOpenDocument(document)
                                },
                                onRename: {
                                    renameInput = document.title
                                    documentToRename = document
                                },
                                onDelete: {
                                    documentToDelete = document
                                }
                            )
                        }
                    }
                    .padding(20)
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(title)
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Defter veya PDF ara..."
        )
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Picker("Sıralama", selection: $sortOrder) {
                        ForEach(DocumentSortOrder.allCases) { order in
                            Text(order.displayName).tag(order)
                        }
                    }
                } label: {
                    Label("Sırala", systemImage: "arrow.up.arrow.down")
                }

                Button {
                    onImportPDF()
                } label: {
                    Label("PDF İçe Aktar", systemImage: "doc.badge.plus")
                }

                Button {
                    onNewNotebook()
                } label: {
                    Label("Yeni Defter", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .alert("Belgeyi Yeniden Adlandır", isPresented: Binding(
            get: { documentToRename != nil },
            set: { if !$0 { documentToRename = nil } }
        )) {
            TextField("Belge adı", text: $renameInput)
            Button("Kaydet") {
                if let doc = documentToRename {
                    store.renameDocument(doc.id, to: renameInput)
                }
                documentToRename = nil
            }
            Button("Vazgeç", role: .cancel) {
                documentToRename = nil
            }
        }
        .confirmationDialog(
            "Belgeyi Sil",
            isPresented: Binding(
                get: { documentToDelete != nil },
                set: { if !$0 { documentToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Kalıcı Olarak Sil", role: .destructive) {
                if let doc = documentToDelete {
                    store.deleteDocument(doc.id)
                }
                documentToDelete = nil
            }
            Button("Vazgeç", role: .cancel) {
                documentToDelete = nil
            }
        } message: {
            if let doc = documentToDelete {
                Text("\"\(doc.title)\" belgesi ve tüm çizimleri silinecek.")
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            ContentUnavailableView {
                Label("Henüz Belge Yok", systemImage: "note.text")
            } description: {
                Text("Yeni bir defter oluşturun veya Dosyalar uygulamasından PDF içe aktarın.")
            } actions: {
                HStack(spacing: 12) {
                    Button {
                        onNewNotebook()
                    } label: {
                        Label("Yeni Defter", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        onImportPDF()
                    } label: {
                        Label("PDF İçe Aktar", systemImage: "doc.badge.plus")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }
}
