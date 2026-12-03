import PencilKit
import SwiftUI

struct NotebookEditorView: View {
    let documentID: UUID
    @Bindable var store: LibraryStore
    let onClose: () -> Void

    @State private var currentPageIndex: Int = 0
    @State private var isToolPickerVisible: Bool = true
    @State private var showPageNavigator: Bool = false
    @State private var showClearConfirmation: Bool = false
    @State private var showRenameAlert: Bool = false
    @State private var renameText: String = ""
    @State private var canvasController = NotebookCanvasController()

    private var document: NoteDocument? {
        store.document(for: documentID)
    }

    var body: some View {
        Group {
            if let doc = document {
                editorContent(for: doc)
            } else {
                ContentUnavailableView(
                    "Defter Bulunamadı",
                    systemImage: "doc.questionmark",
                    description: Text("Bu defter silinmiş veya taşınmış olabilir.")
                )
            }
        }
        .onAppear {
            if let doc = document {
                currentPageIndex = min(doc.lastViewedPageIndex, max(doc.pages.count - 1, 0))
            }
        }
        .onDisappear {
            canvasController.saveNow()
            store.updateLastViewedPage(documentID: documentID, pageIndex: currentPageIndex)
        }
    }

    @ViewBuilder
    private func editorContent(for doc: NoteDocument) -> some View {
        let safeIndex = min(max(currentPageIndex, 0), max(doc.pages.count - 1, 0))
        let currentPage = doc.pages[safeIndex]

        VStack(spacing: 0) {
            topToolbar(doc: doc, safeIndex: safeIndex, currentPage: currentPage)

            Divider()

            NotebookCanvasView(
                pageID: currentPage.id,
                paperColor: doc.paperColor,
                paperTemplate: doc.paperTemplate,
                orientation: doc.pageOrientation,
                pencilOnlyMode: store.pencilOnlyMode,
                isToolPickerVisible: isToolPickerVisible,
                controller: canvasController,
                loadDrawing: { pageID in
                    store.loadNotebookDrawing(documentID: doc.id, pageID: pageID)
                },
                saveDrawing: { pageID, drawing in
                    store.saveNotebookDrawing(drawing, documentID: doc.id, pageID: pageID)
                }
            )
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .sheet(isPresented: $showPageNavigator) {
            PageNavigatorSheet(
                document: doc,
                currentPageIndex: $currentPageIndex,
                store: store,
                onAddPage: {
                    addNewPage(after: safeIndex)
                },
                onDeletePage: { page in
                    deletePage(page, in: doc)
                }
            )
        }
        .confirmationDialog(
            "Sayfayı Temizle",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Tüm Çizimleri Sil", role: .destructive) {
                canvasController.clearPage()
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Bu sayfadaki tüm çizimler kalıcı olarak silinecek.")
        }
        .alert("Defteri Yeniden Adlandır", isPresented: $showRenameAlert) {
            TextField("Defter adı", text: $renameText)
            Button("Kaydet") {
                store.renameDocument(doc.id, to: renameText)
            }
            Button("Vazgeç", role: .cancel) {}
        }
        .onChange(of: currentPageIndex) { _, newValue in
            store.updateLastViewedPage(documentID: doc.id, pageIndex: newValue)
        }
    }

    @ViewBuilder
    private func topToolbar(doc: NoteDocument, safeIndex: Int, currentPage: NotebookPage) -> some View {
        HStack(spacing: 12) {
            Button {
                canvasController.saveNow()
                store.updateLastViewedPage(documentID: doc.id, pageIndex: safeIndex)
                onClose()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left")
                        .fontWeight(.semibold)
                    Text("Kütüphane")
                }
                .font(.subheadline.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                renameText = doc.title
                showRenameAlert = true
            } label: {
                HStack(spacing: 6) {
                    Text(doc.title)
                        .font(.headline)
                        .lineLimit(1)
                    if doc.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            // Page switcher pill
            HStack(spacing: 4) {
                Button {
                    if safeIndex > 0 {
                        canvasController.saveNow()
                        currentPageIndex = safeIndex - 1
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 28, height: 28)
                }
                .disabled(safeIndex == 0)

                Button {
                    canvasController.saveNow()
                    showPageNavigator = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "square.grid.2x2")
                            .font(.caption)
                        Text("\(safeIndex + 1) / \(doc.pages.count)")
                            .font(.subheadline.monospacedDigit().weight(.medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }

                Button {
                    if safeIndex < doc.pages.count - 1 {
                        canvasController.saveNow()
                        currentPageIndex = safeIndex + 1
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 28, height: 28)
                }
                .disabled(safeIndex >= doc.pages.count - 1)

                Divider()
                    .frame(height: 16)
                    .padding(.horizontal, 2)

                Button {
                    addNewPage(after: safeIndex)
                } label: {
                    Image(systemName: "doc.badge.plus")
                        .frame(width: 28, height: 28)
                }
                .help("Yeni Sayfa Ekle")
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(Color(uiColor: .secondarySystemFill))
            )

            Spacer(minLength: 8)

            // Undo / Redo
            HStack(spacing: 4) {
                Button {
                    canvasController.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .frame(width: 32, height: 32)
                }
                .disabled(!canvasController.canUndo)
                .help("Geri Al")

                Button {
                    canvasController.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .frame(width: 32, height: 32)
                }
                .disabled(!canvasController.canRedo)
                .help("Yinele")
            }

            // Pencil-Only quick toggle
            Button {
                store.pencilOnlyMode.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: store.pencilOnlyMode ? "applepencil.tip" : "hand.draw")
                    Text(store.pencilOnlyMode ? "Sadece Kalem" : "Kalem + Parmak")
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(
                            store.pencilOnlyMode
                                ? Color.accentColor
                                : Color(uiColor: .secondarySystemFill)
                        )
                )
                .foregroundStyle(store.pencilOnlyMode ? .white : .primary)
            }
            .buttonStyle(.plain)
            .help("Sadece Apple Pencil ile Çiz modunu aç/kapat")

            // ToolPicker visibility toggle
            Button {
                isToolPickerVisible.toggle()
            } label: {
                Image(systemName: isToolPickerVisible ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle")
                    .font(.title3)
                    .foregroundStyle(isToolPickerVisible ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help("Kalem Araç Çubuğunu Göster/Gizle")

            // More menu
            Menu {
                Button {
                    canvasController.resetZoom()
                } label: {
                    Label("Yakınlaştırmayı Sıfırla", systemImage: "arrow.up.left.and.arrow.down.right")
                }

                Button {
                    store.toggleFavorite(doc.id)
                } label: {
                    Label(
                        doc.isFavorite ? "Favorilerden Çıkar" : "Favorilere Ekle",
                        systemImage: doc.isFavorite ? "star.slash" : "star"
                    )
                }

                Button {
                    renameText = doc.title
                    showRenameAlert = true
                } label: {
                    Label("Yeniden Adlandır", systemImage: "pencil")
                }

                Divider()

                Button(role: .destructive) {
                    showClearConfirmation = true
                } label: {
                    Label("Bu Sayfayı Temizle", systemImage: "eraser")
                }

                if doc.pages.count > 1 {
                    Button(role: .destructive) {
                        deletePage(currentPage, in: doc)
                    } label: {
                        Label("Bu Sayfayı Sil", systemImage: "trash")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func addNewPage(after index: Int) {
        canvasController.saveNow()
        if store.addPage(to: documentID, after: index) != nil {
            currentPageIndex = index + 1
        }
    }

    private func deletePage(_ page: NotebookPage, in doc: NoteDocument) {
        guard doc.pages.count > 1 else { return }
        if let deletedIndex = doc.pages.firstIndex(where: { $0.id == page.id }) {
            store.deletePage(pageID: page.id, from: doc.id)
            let newCount = max(doc.pages.count - 1, 1)
            if currentPageIndex >= newCount {
                currentPageIndex = newCount - 1
            } else if deletedIndex < currentPageIndex {
                currentPageIndex = max(currentPageIndex - 1, 0)
            }
        }
    }
}
