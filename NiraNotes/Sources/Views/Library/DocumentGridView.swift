import SwiftUI
import UniformTypeIdentifiers

enum DocumentSortOrder: String, CaseIterable, Identifiable {
    case custom
    case updatedDescending
    case titleAscending
    case createdDescending

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .custom: return "Özel Sıralama"
        case .updatedDescending: return "Son Düzenlenen"
        case .titleAscending: return "Ada Göre (A-Z)"
        case .createdDescending: return "Oluşturma Tarihi"
        }
    }
}

struct DocumentGridView: View {
    let title: String
    let isInsideFolder: Bool
    let items: [LibraryGridItem]
    let store: LibraryStore
    @Binding var searchText: String
    @Binding var sortOrder: DocumentSortOrder
    let onNavigateBackToRoot: (() -> Void)?
    let onOpenFolder: (NoteFolder) -> Void
    let onRenameFolder: (NoteFolder) -> Void
    let onDeleteFolder: (NoteFolder) -> Void
    let onOpenDocument: (NoteDocument) -> Void
    let onNewNotebook: () -> Void
    let onNewFolder: () -> Void
    let onImportPDF: () -> Void

    @State private var documentToRename: NoteDocument?
    @State private var renameInput: String = ""
    @State private var documentToDelete: NoteDocument?

    // Drag & Drop state
    @State private var draggedItemID: String?
    @State private var highlightedFolderID: UUID?

    private let gridColumns = [
        GridItem(.adaptive(minimum: 185, maximum: 230), spacing: 18)
    ]

    var body: some View {
        Group {
            if items.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: 20) {
                        ForEach(items) { item in
                            gridCell(for: item)
                                .onDrag {
                                    draggedItemID = item.id
                                    return NSItemProvider(object: item.id as NSString)
                                }
                                .onDrop(
                                    of: [UTType.plainText, UTType.text],
                                    delegate: LibraryGridDropDelegate(
                                        targetItem: item,
                                        store: store,
                                        sortOrder: $sortOrder,
                                        draggedItemID: $draggedItemID,
                                        highlightedFolderID: $highlightedFolderID
                                    )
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
            prompt: "Klasör, defter veya PDF ara..."
        )
        .toolbar {
            if isInsideFolder, let onNavigateBackToRoot {
                ToolbarItem(placement: .navigation) {
                    Button {
                        onNavigateBackToRoot()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .fontWeight(.semibold)
                            Text("Tüm Belgeler")
                        }
                    }
                }
            }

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

                if !isInsideFolder {
                    Button {
                        onNewFolder()
                    } label: {
                        Label("Yeni Klasör", systemImage: "folder.badge.plus")
                    }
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
    private func gridCell(for item: LibraryGridItem) -> some View {
        switch item {
        case .folder(let folder):
            FolderCardView(
                folder: folder,
                itemCount: store.documentCount(in: folder.id),
                isDropTargeted: highlightedFolderID == folder.id,
                onOpen: {
                    onOpenFolder(folder)
                },
                onRename: {
                    onRenameFolder(folder)
                },
                onChangeColor: { newColor in
                    store.updateFolderColor(folder.id, to: newColor)
                },
                onDelete: {
                    onDeleteFolder(folder)
                }
            )

        case .document(let document):
            DocumentCardView(
                document: document,
                folder: isInsideFolder ? nil : store.folder(for: document.folderID),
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

    @ViewBuilder
    private var emptyState: some View {
        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            ContentUnavailableView {
                Label(
                    isInsideFolder ? "Bu Klasör Boş" : "Henüz Belge Yok",
                    systemImage: isInsideFolder ? "folder" : "note.text"
                )
            } description: {
                Text(
                    isInsideFolder
                        ? "Bu klasörde yeni bir defter oluşturabilir, PDF içe aktarabilir veya ana dizinden sürükleyip bırakabilirsiniz."
                        : "Yeni bir defter, klasör oluşturun veya Dosyalar uygulamasından PDF içe aktarın."
                )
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

// MARK: - Drag & Drop Delegate (Move Into Folder + Custom Reordering)

@MainActor
private struct LibraryGridDropDelegate: DropDelegate {
    let targetItem: LibraryGridItem
    let store: LibraryStore
    @Binding var sortOrder: DocumentSortOrder
    @Binding var draggedItemID: String?
    @Binding var highlightedFolderID: UUID?

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [UTType.plainText, UTType.text])
    }

    func dropEntered(info: DropInfo) {
        guard let sourceID = draggedItemID, sourceID != targetItem.id else { return }

        // If dragging a document over a folder: highlight the folder for drop-into-folder instead of shuffling it away
        if case .folder(let targetFolder) = targetItem,
           LibraryGridItem.parseDocumentID(from: sourceID) != nil {
            withAnimation(.easeInOut(duration: 0.15)) {
                highlightedFolderID = targetFolder.id
            }
            return
        }

        // Otherwise live-reorder in memory without blocking main thread on disk I/O
        highlightedFolderID = nil
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            sortOrder = .custom
            store.reorderGridItem(sourceID: sourceID, targetID: targetItem.id, persist: false)
        }
    }

    func dropExited(info: DropInfo) {
        if case .folder(let targetFolder) = targetItem, highlightedFolderID == targetFolder.id {
            withAnimation(.easeInOut(duration: 0.15)) {
                highlightedFolderID = nil
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        let localDraggedID = draggedItemID
        highlightedFolderID = nil
        draggedItemID = nil

        if let sourceID = localDraggedID {
            handleCompletedDrop(sourceID: sourceID)
            return true
        }

        // Fallback: read dragged ID asynchronously from NSItemProvider
        if let provider = info.itemProviders(for: [UTType.plainText, UTType.text]).first {
            provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let key = object as? String else { return }
                Task { @MainActor in
                    handleCompletedDrop(sourceID: key)
                }
            }
            return true
        }

        return false
    }

    private func handleCompletedDrop(sourceID: String) {
        guard sourceID != targetItem.id else {
            store.persistItemOrder()
            return
        }

        if case .folder(let targetFolder) = targetItem,
           let docID = LibraryGridItem.parseDocumentID(from: sourceID) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                store.moveDocument(docID, toFolder: targetFolder.id)
            }
            return
        }

        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            sortOrder = .custom
            store.reorderGridItem(sourceID: sourceID, targetID: targetItem.id, persist: true)
        }
    }
}
