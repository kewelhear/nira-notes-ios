import SwiftUI

enum SplitPickerFilter: String, CaseIterable, Identifiable {
    case all
    case notebooks
    case pdfs

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .all: return "Tümü"
        case .notebooks: return "Defterler"
        case .pdfs: return "PDF'ler"
        }
    }
}

/// Document chooser used both inside the empty right pane of Split View and as a sheet when swapping a panel's document.
struct SplitViewDocumentPickerView: View {
    let store: LibraryStore
    let excludedDocumentID: UUID?
    let title: String
    let showsCloseButton: Bool
    let onSelect: (NoteDocument) -> Void
    let onClose: (() -> Void)?

    @State private var searchText: String = ""
    @State private var filter: SplitPickerFilter = .all
    @State private var selectedFolderID: UUID?
    @State private var showNewNotebookSheet: Bool = false
    @State private var pendingCreatedDocument: NoteDocument?

    private var filteredDocuments: [NoteDocument] {
        store.documents
            .filter { doc in
                switch filter {
                case .all: break
                case .notebooks: if doc.kind != .notebook { return false }
                case .pdfs: if doc.kind != .pdf { return false }
                }

                if let folderID = selectedFolderID, doc.folderID != folderID {
                    return false
                }

                let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !query.isEmpty {
                    let matchesTitle = doc.title.localizedCaseInsensitiveContains(query)
                    let matchesFolder = store.folder(for: doc.folderID)?
                        .name.localizedCaseInsensitiveContains(query) ?? false
                    if !matchesTitle && !matchesFolder {
                        return false
                    }
                }
                return true
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()

            // Search & Filter Controls
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Defter veya PDF ara...", text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemGroupedBackground))
                )

                HStack(spacing: 8) {
                    Picker("Tür", selection: $filter) {
                        ForEach(SplitPickerFilter.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    if !store.folders.isEmpty {
                        Menu {
                            Button {
                                selectedFolderID = nil
                            } label: {
                                Label("Tüm Klasörler", systemImage: selectedFolderID == nil ? "checkmark" : "folder")
                            }
                            Divider()
                            ForEach(store.folders) { folder in
                                Button {
                                    selectedFolderID = folder.id
                                } label: {
                                    Label(
                                        folder.name,
                                        systemImage: selectedFolderID == folder.id ? "checkmark" : "folder.fill"
                                    )
                                }
                            }
                        } label: {
                            Image(systemName: selectedFolderID == nil
                                  ? "line.3.horizontal.decrease.circle"
                                  : "line.3.horizontal.decrease.circle.fill")
                                .font(.title3)
                        }
                    }
                }
            }
            .padding(12)

            if filteredDocuments.isEmpty {
                Spacer()
                ContentUnavailableView {
                    Label("Uygun Belge Yok", systemImage: "doc.on.doc")
                } description: {
                    Text("Yan panelde açmak için yeni bir defter oluşturabilir veya filtrenizi temizleyebilirsiniz.")
                } actions: {
                    Button {
                        showNewNotebookSheet = true
                    } label: {
                        Label("Yeni Defter Oluştur", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(filteredDocuments) { doc in
                            documentRow(for: doc)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 20)
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .sheet(isPresented: $showNewNotebookSheet, onDismiss: {
            if let created = pendingCreatedDocument {
                pendingCreatedDocument = nil
                DispatchQueue.main.async {
                    onSelect(created)
                }
            }
        }) {
            NewNotebookSheet(
                folders: store.folders,
                initialFolderID: selectedFolderID
            ) { title, folderID, style in
                let created = store.createNotebook(
                    title: title,
                    folderID: folderID,
                    style: style
                )
                pendingCreatedDocument = created
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "rectangle.split.2x1")
                .foregroundStyle(Color.accentColor)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)

            Spacer()

            Button {
                showNewNotebookSheet = true
            } label: {
                Label("Yeni Defter", systemImage: "plus")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            if showsCloseButton, let onClose {
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("İkinci Paneli Kapat")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder
    private func documentRow(for doc: NoteDocument) -> some View {
        let isOpenElsewhere = (doc.id == excludedDocumentID)
        let folder = store.folder(for: doc.folderID)

        Button {
            guard !isOpenElsewhere else { return }
            onSelect(doc)
        } label: {
            HStack(spacing: 12) {
                thumbnail(for: doc)
                    .frame(width: 44, height: 56)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(doc.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isOpenElsewhere ? .secondary : .primary)
                            .lineLimit(1)

                        if doc.isFavorite {
                            Image(systemName: "star.fill")
                                .font(.caption2)
                                .foregroundStyle(.yellow)
                        }
                    }

                    HStack(spacing: 6) {
                        Text(doc.kind == .pdf ? "PDF" : doc.paperTemplate.displayName)
                        Text("•")
                        Text("\(doc.pageCount) sayfa")
                        if let folder {
                            Text("•")
                            HStack(spacing: 3) {
                                Circle()
                                    .fill(folder.color.swiftUIColor)
                                    .frame(width: 6, height: 6)
                                Text(folder.name)
                            }
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }

                Spacer()

                if isOpenElsewhere {
                    Text("Açık")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
            .opacity(isOpenElsewhere ? 0.65 : 1.0)
        }
        .buttonStyle(.plain)
        .disabled(isOpenElsewhere)
    }

    @ViewBuilder
    private func thumbnail(for doc: NoteDocument) -> some View {
        if let cached = ThumbnailGenerator.shared.cachedThumbnail(for: doc.id) {
            Image(uiImage: cached)
                .resizable()
                .scaledToFill()
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
                )
        } else {
            switch doc.kind {
            case .notebook:
                PaperPreviewView(
                    paperColor: doc.paperColor,
                    paperTemplate: doc.paperTemplate,
                    orientation: doc.pageOrientation,
                    cornerRadius: 6
                )
            case .pdf:
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.red.opacity(0.12))
                    Image(systemName: "doc.richtext.fill")
                        .font(.title3)
                        .foregroundStyle(.red)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.red.opacity(0.25), lineWidth: 1)
                )
            }
        }
    }
}
