import SwiftUI
import UniformTypeIdentifiers

enum SidebarDestination: Hashable {
    case allDocuments
    case favorites
    case agenda
    case folder(UUID)
}

private enum LibraryModalSheet: Identifiable {
    case settings
    case newNotebook
    case newFolder

    var id: String {
        switch self {
        case .settings: return "settings"
        case .newNotebook: return "newNotebook"
        case .newFolder: return "newFolder"
        }
    }
}

struct LibraryRootView: View {
    @Bindable var store: LibraryStore
    @Bindable var agendaStore: AgendaStore
    @Bindable var aiSettings: AISettingsStore
    @Bindable var appSettings: AppSettingsStore
    @Binding var pendingOpenURL: URL?

    @State private var selectedDestination: SidebarDestination? = .allDocuments
    @State private var searchText: String = ""
    @State private var sortOrder: DocumentSortOrder = .custom

    @State private var activeSheet: LibraryModalSheet?
    @State private var showPDFImporter: Bool = false
    @State private var isImportingPDF: Bool = false

    @State private var activeDocument: NoteDocument?
    @State private var pendingDocumentToOpen: NoteDocument?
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
        case .agenda:
            return "Ajanda"
        case .folder(let id):
            return store.folder(for: id)?.name ?? "Klasör"
        }
    }

    private var unifiedGridItems: [LibraryGridItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var rawItems: [LibraryGridItem] = []

        switch selectedDestination {
        case .allDocuments, .none:
            // Unified root view: Folders + root-level Documents together in one grid
            let matchingFolders: [NoteFolder]
            let matchingDocs: [NoteDocument]

            if query.isEmpty {
                matchingFolders = store.folders
                matchingDocs = store.documents.filter { $0.folderID == nil }
            } else {
                matchingFolders = store.folders.filter {
                    $0.name.localizedCaseInsensitiveContains(query)
                }
                matchingDocs = store.documents.filter { doc in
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

            rawItems = matchingFolders.map { .folder($0) } + matchingDocs.map { .document($0) }

        case .favorites:
            let favDocs = store.documents.filter { doc in
                guard doc.isFavorite else { return false }
                guard !query.isEmpty else { return true }
                return doc.title.localizedCaseInsensitiveContains(query)
            }
            rawItems = favDocs.map { .document($0) }

        case .agenda:
            return []

        case .folder(let folderID):
            let folderDocs = store.documents.filter { doc in
                guard doc.folderID == folderID else { return false }
                guard !query.isEmpty else { return true }
                return doc.title.localizedCaseInsensitiveContains(query)
            }
            rawItems = folderDocs.map { .document($0) }
        }

        switch sortOrder {
        case .custom:
            return rawItems.sorted { store.orderIndex(for: $0.id) < store.orderIndex(for: $1.id) }
        case .updatedDescending:
            return rawItems.sorted { $0.sortUpdatedAt > $1.sortUpdatedAt }
        case .titleAscending:
            return rawItems.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .createdDescending:
            return rawItems.sorted { $0.sortCreatedAt > $1.sortCreatedAt }
        }
    }

    var body: some View {
        ZStack {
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

                        NavigationLink(value: SidebarDestination.agenda) {
                            sidebarRow(
                                title: "Ajanda",
                                systemImage: "calendar",
                                color: .indigo,
                                count: agendaStore.todayPendingTaskCount
                            )
                        }
                    }

                    Section {
                        if store.folders.isEmpty {
                            Button {
                                presentSheet(.newFolder)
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
                                presentSheet(.newFolder)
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
                            presentSheet(.settings)
                        } label: {
                            Label("Ayarlar", systemImage: "gearshape")
                        }

                        Button {
                            presentSheet(.newFolder)
                        } label: {
                            Label("Yeni Klasör", systemImage: "folder.badge.plus")
                        }
                    }
                }
            } detail: {
                if selectedDestination == .agenda {
                    AgendaRootView(
                        agendaStore: agendaStore,
                        appSettings: appSettings
                    )
                } else {
                    DocumentGridView(
                        title: currentTitle,
                        isInsideFolder: currentFolderID != nil,
                        items: unifiedGridItems,
                        store: store,
                        searchText: $searchText,
                        sortOrder: $sortOrder,
                        onNavigateBackToRoot: currentFolderID != nil ? {
                            selectedDestination = .allDocuments
                        } : nil,
                        onOpenFolder: { folder in
                            selectedDestination = .folder(folder.id)
                        },
                        onRenameFolder: { folder in
                            renameFolderText = folder.name
                            folderToRename = folder
                        },
                        onDeleteFolder: { folder in
                            folderToDelete = folder
                        },
                        onOpenDocument: { doc in
                            openDocumentSafely(doc)
                        },
                        onNewNotebook: {
                            presentSheet(.newNotebook)
                        },
                        onNewFolder: {
                            presentSheet(.newFolder)
                        },
                        onImportPDF: {
                            guard activeSheet == nil, activeDocument == nil else { return }
                            showPDFImporter = true
                        }
                    )
                }
            }

            if isImportingPDF {
                ZStack {
                    Color.black.opacity(0.20)
                        .ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView()
                            .controlSize(.large)
                        Text("PDF içe aktarılıyor...")
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 22)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .transition(.opacity)
            }
        }
        .sheet(item: $activeSheet, onDismiss: handleSheetDismiss) { sheet in
            switch sheet {
            case .settings:
                SettingsView(
                    appSettings: appSettings,
                    store: store,
                    aiSettings: aiSettings
                )

            case .newNotebook:
                NewNotebookSheet(
                    folders: store.folders,
                    initialFolderID: currentFolderID,
                    initialColor: appSettings.defaultPaperColor,
                    initialTemplate: appSettings.defaultPaperTemplate
                ) { title, folderID, style in
                    let newDoc = store.createNotebook(
                        title: title,
                        folderID: folderID,
                        style: style
                    )
                    // Queue opening until sheet finishes dismissing to avoid iPadOS modal presentation deadlock
                    pendingDocumentToOpen = newDoc
                }

            case .newFolder:
                NewFolderSheet { name, color in
                    _ = store.createFolder(name: name, color: color)
                }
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
                appSettings: appSettings,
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

    // MARK: - Safe Modal Presentation Helpers

    private func presentSheet(_ sheet: LibraryModalSheet) {
        guard activeDocument == nil, activeSheet == nil else { return }
        activeSheet = sheet
    }

    private func openDocumentSafely(_ doc: NoteDocument) {
        guard activeDocument == nil else { return }
        if activeSheet != nil {
            pendingDocumentToOpen = doc
            activeSheet = nil
        } else {
            activeDocument = doc
        }
    }

    private func handleSheetDismiss() {
        guard let pending = pendingDocumentToOpen else { return }
        pendingDocumentToOpen = nil
        DispatchQueue.main.async {
            if self.activeDocument == nil {
                self.activeDocument = pending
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
            guard !urls.isEmpty else { return }
            let targetFolderID = currentFolderID
            isImportingPDF = true

            Task {
                var lastImported: NoteDocument?
                for url in urls {
                    do {
                        lastImported = try await store.importPDFAsync(from: url, into: targetFolderID)
                    } catch {
                        store.errorMessage = "PDF içe aktarılamadı: \(error.localizedDescription)"
                    }
                }
                isImportingPDF = false

                if urls.count == 1, let doc = lastImported {
                    // Brief yield so fileImporter's UIKit dismissal completes cleanly before fullScreenCover presents
                    try? await Task.sleep(for: .milliseconds(160))
                    openDocumentSafely(doc)
                }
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
        let targetFolderID = currentFolderID
        isImportingPDF = true

        Task {
            do {
                let imported = try await store.importPDFAsync(from: url, into: targetFolderID)
                isImportingPDF = false
                openDocumentSafely(imported)
            } catch {
                isImportingPDF = false
                store.errorMessage = "PDF açılamadı: \(error.localizedDescription)"
            }
        }
    }
}
