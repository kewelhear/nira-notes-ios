import SwiftUI
import UniformTypeIdentifiers

enum SidebarDestination: Hashable {
    case allDocuments
    case favorites
    case folder(UUID)
}

struct LibraryRootView: View {
    @Bindable var store: LibraryStore
    @Bindable var aiSettings: AISettingsStore
    @Binding var pendingOpenURL: URL?

    @State private var selectedDestination: SidebarDestination? = .allDocuments
    @State private var searchText: String = ""
    @State private var sortOrder: DocumentSortOrder = .updatedDescending

    @State private var showNewNotebookSheet: Bool = false
    @State private var showNewFolderSheet: Bool = false
    @State private var showPDFImporter: Bool = false
    @State private var showSettingsSheet: Bool = false

    @State private var activeDocument: NoteDocument?
    @State private var folderToRename: NoteFolder?
    @State private var renameFolderText: String = ""
    @State private var folderToDelete: NoteFolder?

    private var currentFolderID: UUID? {
        if case .folder(let id) = selectedDestination {
            return id
        }
        return nil
    }

    private var currentTitle: String {
        switch selectedDestination {
        case .allDocuments, .none:
            return "Tüm Belgeler"
        case .favorites:
            return "Favoriler"
        case .folder(let id):
            return store.folder(for: id)?.name ?? "Klasör"
        }
    }

    private var filteredDocuments: [NoteDocument] {
        let base: [NoteDocument]
        switch selectedDestination {
        case .allDocuments, .none:
            base = store.documents
        case .favorites:
            base = store.documents.filter(\.isFavorite)
        case .folder(let id):
            base = store.documents.filter { $0.folderID == id }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let searched: [NoteDocument]
        if query.isEmpty {
            searched = base
        } else {
            searched = base.filter { doc in
                if doc.title.localizedCaseInsensitiveContains(query) {
                    return true
                }
                if let folder = store.folder(for: doc.folderID),
                   folder.name.localizedCaseInsensitiveContains(query) {
                    return true
                }
                return false
            }
        }

        switch sortOrder {
        case .updatedDescending:
            return searched.sorted { $0.updatedAt > $1.updatedAt }
        case .titleAscending:
            return searched.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .createdDescending:
            return searched.sorted { $0.createdAt > $1.createdAt }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedDestination) {
                Section("Kütüphane") {
                    NavigationLink(value: SidebarDestination.allDocuments) {
                        sidebarRow(
                            title: "Tüm Belgeler",
                            systemImage: "doc.on.doc.fill",
                            color: .accentColor,
                            count: store.documents.count
                        )
                    }

                    NavigationLink(value: SidebarDestination.favorites) {
                        sidebarRow(
                            title: "Favoriler",
                            systemImage: "star.fill",
                            color: .yellow,
                            count: store.favoritesCount
                        )
                    }
                }

                Section {
                    if store.folders.isEmpty {
                        Button {
                            showNewFolderSheet = true
                        } label: {
                            Label("İlk Klasörünüzü Ekleyin", systemImage: "folder.badge.plus")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(store.folders) { folder in
                            NavigationLink(value: SidebarDestination.folder(folder.id)) {
                                sidebarRow(
                                    title: folder.name,
                                    systemImage: "folder.fill",
                                    color: folder.color.swiftUIColor,
                                    count: store.documentCount(in: folder.id)
                                )
                            }
                            .contextMenu {
                                Button {
                                    renameFolderText = folder.name
                                    folderToRename = folder
                                } label: {
                                    Label("Yeniden Adlandır", systemImage: "pencil")
                                }

                                Menu("Renk Değiştir") {
                                    ForEach(FolderColor.allCases) { color in
                                        Button {
                                            store.updateFolderColor(folder.id, to: color)
                                        } label: {
                                            Label(color.displayName, systemImage: "circle.fill")
                                        }
                                    }
                                }

                                Divider()

                                Button(role: .destructive) {
                                    folderToDelete = folder
                                } label: {
                                    Label("Klasörü Sil", systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    folderToDelete = folder
                                } label: {
                                    Label("Sil", systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("Klasörler")
                        Spacer()
                        Button {
                            showNewFolderSheet = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.caption.weight(.bold))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Yeni Klasör")
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Nira Notes")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        showSettingsSheet = true
                    } label: {
                        Label("Ayarlar", systemImage: "gearshape")
                    }

                    Button {
                        showNewFolderSheet = true
                    } label: {
                        Label("Yeni Klasör", systemImage: "folder.badge.plus")
                    }
                }
            }
        } detail: {
            DocumentGridView(
                title: currentTitle,
                documents: filteredDocuments,
                store: store,
                searchText: $searchText,
                sortOrder: $sortOrder,
                onOpenDocument: { doc in
                    activeDocument = doc
                },
                onNewNotebook: {
                    showNewNotebookSheet = true
                },
                onImportPDF: {
                    showPDFImporter = true
                }
            )
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsView(aiSettings: aiSettings)
        }
        .sheet(isPresented: $showNewNotebookSheet) {
            NewNotebookSheet(
                folders: store.folders,
                initialFolderID: currentFolderID
            ) { title, folderID, color, template, orientation in
                let newDoc = store.createNotebook(
                    title: title,
                    folderID: folderID,
                    paperColor: color,
                    paperTemplate: template,
                    orientation: orientation
                )
                activeDocument = newDoc
            }
        }
        .sheet(isPresented: $showNewFolderSheet) {
            NewFolderSheet { name, color in
                let created = store.createFolder(name: name, color: color)
                selectedDestination = .folder(created.id)
            }
        }
        .fileImporter(
            isPresented: $showPDFImporter,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: true
        ) { result in
            handlePDFImportResult(result)
        }
        .fullScreenCover(item: $activeDocument) { doc in
            DocumentEditorContainerView(
                document: doc,
                store: store,
                aiSettings: aiSettings,
                onClose: {
                    activeDocument = nil
                }
            )
        }
        .alert("Klasörü Yeniden Adlandır", isPresented: Binding(
            get: { folderToRename != nil },
            set: { if !$0 { folderToRename = nil } }
        )) {
            TextField("Klasör adı", text: $renameFolderText)
            Button("Kaydet") {
                if let folder = folderToRename {
                    store.renameFolder(folder.id, to: renameFolderText)
                }
                folderToRename = nil
            }
            Button("Vazgeç", role: .cancel) {
                folderToRename = nil
            }
        }
        .confirmationDialog(
            "Klasörü Sil",
            isPresented: Binding(
                get: { folderToDelete != nil },
                set: { if !$0 { folderToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Klasörü Sil", role: .destructive) {
                if let folder = folderToDelete {
                    if selectedDestination == .folder(folder.id) {
                        selectedDestination = .allDocuments
                    }
                    store.deleteFolder(folder.id)
                }
                folderToDelete = nil
            }
            Button("Vazgeç", role: .cancel) {
                folderToDelete = nil
            }
        } message: {
            if let folder = folderToDelete {
                Text("\"\(folder.name)\" klasörü silinecek. İçindeki belgeler Tüm Belgeler altında saklanmaya devam eder.")
            }
        }
        .alert("Hata", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) {
                store.errorMessage = nil
            }
        } message: {
            Text(store.errorMessage ?? "")
        }
        .onChange(of: pendingOpenURL) { _, newURL in
            if let url = newURL {
                handleIncomingExternalURL(url)
                pendingOpenURL = nil
            }
        }
        .onAppear {
            if let url = pendingOpenURL {
                handleIncomingExternalURL(url)
                pendingOpenURL = nil
            }
        }
    }

    private func sidebarRow(title: String, systemImage: String, color: Color, count: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(color)
                .frame(width: 22)
            Text(title)
                .lineLimit(1)
            Spacer()
            if count > 0 {
                Text("\(count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func handlePDFImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            var lastImported: NoteDocument?
            for url in urls {
                do {
                    lastImported = try store.importPDF(from: url, into: currentFolderID)
                } catch {
                    store.errorMessage = "PDF içe aktarılamadı: \(error.localizedDescription)"
                }
            }
            if urls.count == 1, let doc = lastImported {
                activeDocument = doc
            }
        case .failure(let error):
            store.errorMessage = "Dosya seçimi başarısız oldu: \(error.localizedDescription)"
        }
    }

    private func handleIncomingExternalURL(_ url: URL) {
        guard url.pathExtension.lowercased() == "pdf"
            || (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType?.conforms(to: .pdf)) == true else {
            return
        }
        do {
            let imported = try store.importPDF(from: url, into: currentFolderID)
            activeDocument = imported
        } catch {
            store.errorMessage = "PDF açılamadı: \(error.localizedDescription)"
        }
    }
}
