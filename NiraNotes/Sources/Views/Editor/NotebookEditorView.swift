import PencilKit
import SwiftUI
import UIKit

private enum NotebookModalSheet: Identifiable {
    case pageNavigator
    case sharePDF(ExportedPDFItem)

    var id: String {
        switch self {
        case .pageNavigator: return "pageNavigator"
        case .sharePDF(let item): return "sharePDF-\(item.id.uuidString)"
        }
    }
}

struct NotebookEditorView: View {
    let documentID: UUID
    @Bindable var store: LibraryStore
    @Bindable var aiSettings: AISettingsStore
    let paneSlot: EditorPaneSlot
    let isSplitMode: Bool
    let isGeminiDrawerOpen: Bool
    let isRegionTranslateActive: Bool
    @Bindable var toolPickerManager: WorkspaceToolPickerManager
    let onClose: () -> Void
    let onToggleSplitView: () -> Void
    let onToggleGeminiDrawer: () -> Void
    let onStartRegionTranslate: () -> Void
    let onTranslateFullPage: () -> Void
    let onRegisterPaneContext: (EditorPaneSlot, EditorPaneContext) -> Void
    let onRegionCaptured: (UIImage, String) -> Void
    let onCancelRegionTranslate: () -> Void
    var onSwitchDocument: (() -> Void)? = nil
    var onClosePane: (() -> Void)? = nil

    @State private var currentPageIndex: Int = 0
    @State private var activeSheet: NotebookModalSheet?
    @State private var showClearConfirmation: Bool = false
    @State private var showRenameAlert: Bool = false
    @State private var renameText: String = ""
    @State private var canvasController = NotebookCanvasController()

    @State private var isExportingPDF: Bool = false
    @State private var exportErrorMessage: String?

    private var document: NoteDocument? {
        store.document(for: documentID)
    }

    private var isActivePane: Bool {
        toolPickerManager.activePane == paneSlot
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
                publishPaneContext(for: doc, pageIndex: currentPageIndex)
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

        ZStack {
            VStack(spacing: 0) {
                if isSplitMode {
                    compactSplitToolbar(doc: doc, safeIndex: safeIndex, currentPage: currentPage)
                    Divider()
                } else {
                    fullTopToolbar(doc: doc, safeIndex: safeIndex, currentPage: currentPage)
                    Divider()
                    if toolPickerManager.isToolPickerVisible {
                        CustomDrawingToolbarView(manager: toolPickerManager)
                    }
                }

                ZStack {
                    NotebookCanvasView(
                        documentID: doc.id,
                        pageID: currentPage.id,
                        drawingURL: store.notebookDrawingURL(documentID: doc.id, pageID: currentPage.id),
                        paperColor: doc.paperColor,
                        paperTemplate: doc.paperTemplate,
                        orientation: doc.pageOrientation,
                        pencilOnlyMode: store.pencilOnlyMode,
                        paneSlot: paneSlot,
                        toolPickerManager: toolPickerManager,
                        store: store,
                        controller: canvasController,
                        saveDrawing: { pageID, drawing in
                            store.saveNotebookDrawing(drawing, documentID: doc.id, pageID: pageID)
                        }
                    )
                    .ignoresSafeArea(.container, edges: .bottom)

                    if isRegionTranslateActive {
                        RegionTranslationOverlayView(
                            targetLanguage: aiSettings.targetTranslationLanguage,
                            onRegionSelected: { rect, overlaySize in
                                captureAndEmitRegion(
                                    rect: rect,
                                    overlaySize: overlaySize,
                                    label: "\(doc.title) • Sayfa \(safeIndex + 1)"
                                )
                            },
                            onTranslateFullPage: {
                                onTranslateFullPage()
                            },
                            onCancel: {
                                onCancelRegionTranslate()
                            }
                        )
                    }
                }
            }

            if isExportingPDF {
                exportProgressOverlay
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .pageNavigator:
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
            case .sharePDF(let item):
                ActivityShareSheet(items: [item.url])
                    .ignoresSafeArea()
            }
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
        .alert("PDF Dışa Aktarma Hatası", isPresented: Binding(
            get: { exportErrorMessage != nil },
            set: { if !$0 { exportErrorMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) {
                exportErrorMessage = nil
            }
        } message: {
            Text(exportErrorMessage ?? "")
        }
        .onChange(of: currentPageIndex) { _, newValue in
            store.updateLastViewedPage(documentID: doc.id, pageIndex: newValue)
            publishPaneContext(for: doc, pageIndex: newValue)
        }
        .onChange(of: doc.pages.count) { _, _ in
            publishPaneContext(for: doc, pageIndex: safeIndex)
        }
        .onChange(of: doc.title) { _, _ in
            publishPaneContext(for: doc, pageIndex: safeIndex)
        }
    }

    // MARK: - Full Single-Pane Toolbar

    @ViewBuilder
    private func fullTopToolbar(doc: NoteDocument, safeIndex: Int, currentPage: NotebookPage) -> some View {
        HStack(spacing: 8) {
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

            Spacer(minLength: 4)

            pageSwitcherPill(doc: doc, safeIndex: safeIndex)

            Spacer(minLength: 4)

            undoRedoButtons

            // Split View Toggle
            Button {
                canvasController.saveNow()
                onToggleSplitView()
            } label: {
                Image(systemName: "rectangle.split.2x1")
                    .font(.body.weight(.medium))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Yan Yana Split View Aç")

            // Translate Menu
            Menu {
                Button {
                    canvasController.saveNow()
                    onStartRegionTranslate()
                } label: {
                    Label("Bölge Seçerek Çevir", systemImage: "crop")
                }

                Button {
                    canvasController.saveNow()
                    onTranslateFullPage()
                } label: {
                    Label("Tüm Sayfayı Çevir", systemImage: "doc.text")
                }

                Divider()

                Picker("Hedef Dil", selection: $aiSettings.targetTranslationLanguage) {
                    ForEach(TranslationLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
            } label: {
                Image(systemName: "globe")
                    .font(.body.weight(.medium))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(isRegionTranslateActive ? Color.accentColor : nil)
            .help("Anında Çeviri (Bölge veya Tüm Sayfa)")

            // Gemini AI Drawer Toggle
            Button {
                canvasController.saveNow()
                onToggleGeminiDrawer()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                    Text("AI")
                        .font(.caption.weight(.bold))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(
                            isGeminiDrawerOpen
                                ? Color.accentColor
                                : Color.accentColor.opacity(0.14)
                        )
                )
                .foregroundStyle(isGeminiDrawerOpen ? .white : Color.accentColor)
            }
            .buttonStyle(.plain)
            .help("Gemini AI Asistanını Aç/Kapat")

            // Export PDF
            Button {
                exportAsPDF(doc: doc)
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.body.weight(.medium))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isExportingPDF)
            .help("PDF Olarak Dışa Aktar")

            // Pencil-Only quick toggle
            Button {
                store.pencilOnlyMode.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: store.pencilOnlyMode ? "applepencil.tip" : "hand.draw")
                    Text(store.pencilOnlyMode ? "Sadece Kalem" : "Kalem + Parmak")
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 9)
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
                toolPickerManager.isToolPickerVisible.toggle()
            } label: {
                Image(
                    systemName: toolPickerManager.isToolPickerVisible
                        ? "pencil.tip.crop.circle.fill"
                        : "pencil.tip.crop.circle"
                )
                .font(.title3)
                .foregroundStyle(toolPickerManager.isToolPickerVisible ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help("Kalem Araç Çubuğunu Göster/Gizle")

            moreMenu(doc: doc, currentPage: currentPage)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - Compact Split View Pane Toolbar

    @ViewBuilder
    private func compactSplitToolbar(doc: NoteDocument, safeIndex: Int, currentPage: NotebookPage) -> some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(isActivePane ? Color.accentColor : Color.clear)
                .frame(height: 3)
                .animation(.easeInOut(duration: 0.15), value: isActivePane)

            HStack(spacing: 6) {
                Button {
                    canvasController.requestFocus()
                    onSwitchDocument?()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: doc.paperTemplate.systemImage)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isActivePane ? Color.accentColor : .secondary)
                        Text(doc.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                pageSwitcherPill(doc: doc, safeIndex: safeIndex, compact: true)

                undoRedoButtons

                Button {
                    exportAsPDF(doc: doc)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .disabled(isExportingPDF)
                .help("PDF Olarak Dışa Aktar")

                moreMenu(doc: doc, currentPage: currentPage)

                if paneSlot == .secondary, let onClosePane {
                    Button {
                        canvasController.saveNow()
                        onClosePane()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("İkinci Paneli Kapat")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(uiColor: .secondarySystemBackground))
            .contentShape(Rectangle())
            .onTapGesture {
                canvasController.requestFocus()
            }
        }
    }

    // MARK: - Reusable Subviews

    @ViewBuilder
    private func pageSwitcherPill(doc: NoteDocument, safeIndex: Int, compact: Bool = false) -> some View {
        HStack(spacing: compact ? 2 : 4) {
            Button {
                canvasController.requestFocus()
                if safeIndex > 0 {
                    canvasController.saveNow()
                    currentPageIndex = safeIndex - 1
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(compact ? .caption : .subheadline)
                    .frame(width: compact ? 24 : 26, height: compact ? 24 : 26)
            }
            .disabled(safeIndex == 0)

            Button {
                canvasController.requestFocus()
                canvasController.saveNow()
                activeSheet = .pageNavigator
            } label: {
                HStack(spacing: 4) {
                    if !compact {
                        Image(systemName: "square.grid.2x2")
                            .font(.caption)
                    }
                    Text("\(safeIndex + 1)/\(doc.pages.count)")
                        .font((compact ? Font.caption : Font.subheadline).monospacedDigit().weight(.medium))
                }
                .padding(.horizontal, compact ? 5 : 7)
                .padding(.vertical, 3)
            }

            Button {
                canvasController.requestFocus()
                if safeIndex < doc.pages.count - 1 {
                    canvasController.saveNow()
                    currentPageIndex = safeIndex + 1
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(compact ? .caption : .subheadline)
                    .frame(width: compact ? 24 : 26, height: compact ? 24 : 26)
            }
            .disabled(safeIndex >= doc.pages.count - 1)

            Divider()
                .frame(height: 14)
                .padding(.horizontal, 2)

            Button {
                canvasController.requestFocus()
                addNewPage(after: safeIndex)
            } label: {
                Image(systemName: "doc.badge.plus")
                    .font(compact ? .caption : .subheadline)
                    .frame(width: compact ? 24 : 26, height: compact ? 24 : 26)
            }
            .help("Yeni Sayfa Ekle")
        }
        .padding(.horizontal, compact ? 4 : 6)
        .padding(.vertical, 3)
        .background(
            Capsule()
                .fill(Color(uiColor: .secondarySystemFill))
        )
    }

    private var undoRedoButtons: some View {
        HStack(spacing: 2) {
            Button {
                canvasController.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .frame(width: 26, height: 26)
            }
            .disabled(!canvasController.canUndo)
            .help("Geri Al")

            Button {
                canvasController.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .frame(width: 26, height: 26)
            }
            .disabled(!canvasController.canRedo)
            .help("Yinele")
        }
    }

    @ViewBuilder
    private func moreMenu(doc: NoteDocument, currentPage: NotebookPage) -> some View {
        Menu {
            if isSplitMode, let onSwitchDocument {
                Button {
                    canvasController.saveNow()
                    onSwitchDocument()
                } label: {
                    Label("Paneldeki Belgeyi Değiştir", systemImage: "doc.on.doc")
                }

                Divider()
            }

            Button {
                exportAsPDF(doc: doc)
            } label: {
                Label("PDF Olarak Dışa Aktar", systemImage: "square.and.arrow.up")
            }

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
                .font(isSplitMode ? .body : .title3)
        }
    }

    private var exportProgressOverlay: some View {
        ZStack {
            Color.black.opacity(0.22)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text("PDF hazırlanıyor...")
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 14, x: 0, y: 6)
        }
        .transition(.opacity)
    }

    // MARK: - Actions & Context Registration

    private func publishPaneContext(for doc: NoteDocument, pageIndex: Int) {
        let clamped = min(max(pageIndex, 0), max(doc.pages.count - 1, 0))
        let pageID = doc.pages[clamped].id

        let context = EditorPaneContext(
            documentID: doc.id,
            documentTitle: doc.title,
            pageNumber: clamped + 1,
            totalPages: doc.pages.count,
            renderFullPage: { [store, canvasController] in
                canvasController.saveNow()
                guard let freshDoc = store.document(for: doc.id) else { return nil }
                return await PageSnapshotRenderer.renderNotebookPage(
                    document: freshDoc,
                    pageID: pageID,
                    store: store,
                    scale: 2.0
                )
            },
            captureViewport: { [canvasController] in
                canvasController.saveNow()
                return canvasController.captureViewportSnapshot()
            },
            extractPageText: { [store, canvasController] in
                canvasController.saveNow()
                guard let freshDoc = store.document(for: doc.id) else { return nil }
                return await LocalTextExtractor.extractFromNotebookPage(
                    document: freshDoc,
                    pageID: pageID,
                    store: store
                )
            }
        )
        onRegisterPaneContext(paneSlot, context)
    }

    private func captureAndEmitRegion(rect: CGRect, overlaySize: CGSize, label: String) {
        canvasController.saveNow()
        guard let viewportImage = canvasController.captureViewportSnapshot(),
              let cropped = PageSnapshotRenderer.cropViewportImage(
                  viewportImage,
                  rectInView: rect,
                  viewSize: overlaySize
              ) else {
            onCancelRegionTranslate()
            return
        }
        onRegionCaptured(cropped, label)
    }

    private func exportAsPDF(doc: NoteDocument) {
        guard !isExportingPDF else { return }
        canvasController.saveNow()
        isExportingPDF = true

        Task {
            do {
                let url = try await PDFExporter.export(document: doc, store: store)
                isExportingPDF = false
                activeSheet = .sharePDF(ExportedPDFItem(url: url))
            } catch {
                isExportingPDF = false
                exportErrorMessage = error.localizedDescription
            }
        }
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
