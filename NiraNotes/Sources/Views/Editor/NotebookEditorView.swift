import PencilKit
import SwiftUI
import UIKit

private enum NotebookModalSheet: Identifiable {
    case pageNavigator
    case templateCustomizer
    case sharePDF(ExportedPDFItem)
    case shareImage(SharedImageItem)

    var id: String {
        switch self {
        case .pageNavigator: return "pageNavigator"
        case .templateCustomizer: return "templateCustomizer"
        case .sharePDF(let item): return "sharePDF-\(item.id.uuidString)"
        case .shareImage(let item): return "shareImage-\(item.id.uuidString)"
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
    let isPortalBrowserOpen: Bool
    let isLocalBridgeRunning: Bool
    let isRegionTranslateActive: Bool
    let scrollMode: DocumentScrollMode
    @Bindable var toolPickerManager: WorkspaceToolPickerManager
    let onClose: () -> Void
    let onToggleSplitView: () -> Void
    let onToggleGeminiDrawer: () -> Void
    let onTogglePortalBrowser: () -> Void
    let onOpenLocalBridge: () -> Void
    let onStartRegionTranslate: () -> Void
    let onRegisterPaneContext: (EditorPaneSlot, EditorPaneContext) -> Void
    let onRegionCaptured: (UIImage, String) -> Void
    let onCancelRegionTranslate: () -> Void
    var onSwitchDocument: (() -> Void)? = nil
    var onClosePane: (() -> Void)? = nil

    @State private var didPerformInitialAppear: Bool = false

    @State private var activeSheet: NotebookModalSheet?
    @State private var showClearConfirmation: Bool = false
    @State private var showRenameAlert: Bool = false
    @State private var renameText: String = ""
    @State private var canvasController = NotebookCanvasController()

    // In-place page overlay translation state
    @State private var isExtractingInPlace: Bool = false
    @State private var inPlaceTranslationPageID: UUID?
    @State private var inPlaceTranslationData: PositionedPageText?
    @State private var showInPlaceTranslation: Bool = true
    @State private var inPlaceNoticeMessage: String?

    @State private var isExportingPDF: Bool = false
    @State private var exportErrorMessage: String?
    @State private var screenshotToastMessage: String?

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
            guard !didPerformInitialAppear else { return }
            didPerformInitialAppear = true
            if let doc = document {
                let idx = min(doc.lastViewedPageIndex, max(doc.pages.count - 1, 0))
                canvasController.currentPageIndex = idx
                publishPaneContext(for: doc, pageIndex: idx)
            }
        }
        .onDisappear {
            canvasController.saveNow()
            store.flushPendingDrawingWrites()
            store.updateLastViewedPage(documentID: documentID, pageIndex: canvasController.currentPageIndex)
            store.touchDocument(documentID)
            store.refreshThumbnailNow(for: documentID, bumpVersion: true)
        }
    }

    @ViewBuilder
    private func editorContent(for doc: NoteDocument) -> some View {
        let safeIndex = min(max(canvasController.currentPageIndex, 0), max(doc.pages.count - 1, 0))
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

                ZStack(alignment: .top) {
                    // Single native UIKit UIScrollView continuous vertical stack (supports mixed page sizes & custom templates)
                    NotebookCanvasView(
                        documentID: doc.id,
                        pages: doc.pages.map {
                            NotebookPageRenderConfig(id: $0.id, style: doc.effectiveStyle(for: $0))
                        },
                        initialPageIndex: doc.lastViewedPageIndex,
                        pencilOnlyMode: store.pencilOnlyMode,
                        scrollMode: scrollMode,
                        paneSlot: paneSlot,
                        toolPickerManager: toolPickerManager,
                        store: store,
                        controller: canvasController,
                        onAddPageAtEnd: {
                            addNewPage(after: doc.pages.count - 1, scrollToNew: true)
                        }
                    )
                    .ignoresSafeArea(.container, edges: .bottom)

                    if let targetPageID = inPlaceTranslationPageID,
                       let translationData = inPlaceTranslationData {
                        let targetStyle = doc.effectiveStyle(forPageID: targetPageID)
                        InPlaceTranslationControlBar(
                            positionedPage: translationData,
                            aiSettings: aiSettings,
                            showTranslated: $showInPlaceTranslation,
                            onBlocksTranslated: { blocks in
                                canvasController.setInPlaceTranslation(
                                    pageID: targetPageID,
                                    blocks: blocks,
                                    backgroundColor: targetStyle.paperColor.uiColor,
                                    textColor: targetStyle.paperColor.isDark ? .white : .black,
                                    visible: showInPlaceTranslation
                                )
                            },
                            onDismiss: {
                                clearInPlaceTranslation()
                            }
                        )
                        .id(targetPageID)
                        .zIndex(20)
                    }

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
                                onCancelRegionTranslate()
                                startInPlaceTranslation(for: doc, page: currentPage)
                            },
                            onCancel: {
                                onCancelRegionTranslate()
                            }
                        )
                    }

                    if toolPickerManager.isScreenshotModeActive && (!isSplitMode || isActivePane) {
                        RegionScreenshotOverlayView(
                            onCopyRegion: { rect, overlaySize in
                                handleScreenshotAction(rect: rect, overlaySize: overlaySize, share: false)
                            },
                            onShareRegion: { rect, overlaySize in
                                handleScreenshotAction(rect: rect, overlaySize: overlaySize, share: true)
                            },
                            onCancel: {
                                toolPickerManager.exitScreenshotMode()
                            }
                        )
                        .ignoresSafeArea(.container, edges: .bottom)
                        .zIndex(22)
                    }

                    if let toast = screenshotToastMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text(toast)
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(.ultraThickMaterial, in: Capsule())
                        .shadow(color: .black.opacity(0.16), radius: 8, x: 0, y: 3)
                        .padding(.top, 14)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        .zIndex(24)
                        .allowsHitTesting(false)
                    }

                    if isExtractingInPlace {
                        ZStack {
                            Color.black.opacity(0.20)
                                .ignoresSafeArea()
                            VStack(spacing: 10) {
                                ProgressView()
                                    .controlSize(.large)
                                Text("Sayfa metni taranıyor (Vision OCR)...")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .padding(.horizontal, 24)
                            .padding(.vertical, 18)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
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
                    currentPageIndex: Binding(
                        get: { safeIndex },
                        set: { newIndex in
                            jumpToPage(newIndex, in: doc)
                        }
                    ),
                    store: store,
                    onAddPage: {
                        addNewPage(after: safeIndex, scrollToNew: true)
                    },
                    onDeletePage: { page in
                        deletePage(page, in: doc)
                    }
                )
            case .templateCustomizer:
                PaperTemplateCustomizerSheet(
                    initialStyle: doc.effectiveStyle(for: currentPage),
                    pageNumber: safeIndex + 1,
                    totalPages: doc.pages.count
                ) { updatedStyle, scope in
                    canvasController.saveNow()
                    store.applyPaperStyle(
                        updatedStyle,
                        to: doc.id,
                        pageID: currentPage.id,
                        scope: scope
                    )
                }
            case .sharePDF(let item):
                ActivityShareSheet(items: [item.url])
                    .ignoresSafeArea()
            case .shareImage(let item):
                ActivityShareSheet(items: [item.image])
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
            Text("Aktif sayfadaki tüm çizimler kalıcı olarak silinecek.")
        }
        .alert("Defteri Yeniden Adlandır", isPresented: $showRenameAlert) {
            TextField("Defter adı", text: $renameText)
            Button("Kaydet") {
                store.renameDocument(doc.id, to: renameText)
            }
            Button("Vazgeç", role: .cancel) {}
        }
        .alert("Bilgi", isPresented: Binding(
            get: { exportErrorMessage != nil || inPlaceNoticeMessage != nil },
            set: {
                if !$0 {
                    exportErrorMessage = nil
                    inPlaceNoticeMessage = nil
                }
            }
        )) {
            Button("Tamam", role: .cancel) {
                exportErrorMessage = nil
                inPlaceNoticeMessage = nil
            }
        } message: {
            Text(exportErrorMessage ?? inPlaceNoticeMessage ?? "")
        }
        .onChange(of: canvasController.currentPageIndex) { _, newValue in
            let clamped = min(max(newValue, 0), max(doc.pages.count - 1, 0))
            // Do NOT mutate @Observable store.documents here (deferred to onDisappear/onClose)
            publishPaneContext(for: doc, pageIndex: clamped)
        }
        .onChange(of: showInPlaceTranslation) { _, newValue in
            canvasController.setInPlaceTranslationVisible(newValue)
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

            // Sayfa Araçları (In-Place Translation, Mini University Portal Browser, Quick Page Actions)
            pageToolsMenu(doc: doc, safeIndex: safeIndex, currentPage: currentPage)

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
                .foregroundStyle(isGeminiDrawerOpen ? Color.white : Color.accentColor)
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
                Image(systemName: store.pencilOnlyMode ? "applepencil.tip" : "hand.draw")
                    .font(.body.weight(.medium))
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(store.pencilOnlyMode ? Color.accentColor : Color(uiColor: .secondarySystemFill))
                    )
                    .foregroundStyle(store.pencilOnlyMode ? Color.white : Color.primary)
            }
            .buttonStyle(.plain)
            .help(store.pencilOnlyMode ? "Sadece Apple Pencil ile Çiz (Açık)" : "Kalem + Parmak ile Çiz")

            // Custom Pen Bar visibility toggle
            Button {
                toolPickerManager.isToolPickerVisible.toggle()
            } label: {
                Image(
                    systemName: toolPickerManager.isToolPickerVisible
                        ? "pencil.tip.crop.circle.fill"
                        : "pencil.tip.crop.circle"
                )
                .font(.title3)
                .foregroundStyle(toolPickerManager.isToolPickerVisible ? Color.accentColor : Color.secondary)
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
                            .foregroundStyle(isActivePane ? Color.accentColor : Color.secondary)
                        Text(doc.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.secondary)
                    }
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                pageSwitcherPill(doc: doc, safeIndex: safeIndex, compact: true)

                pageToolsMenu(doc: doc, safeIndex: safeIndex, currentPage: currentPage, compact: true)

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
                            .foregroundStyle(Color.secondary)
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

    // MARK: - Sayfa Araçları Menu

    @ViewBuilder
    private func pageToolsMenu(
        doc: NoteDocument,
        safeIndex: Int,
        currentPage: NotebookPage,
        compact: Bool = false
    ) -> some View {
        let isTranslatingThisPage = (inPlaceTranslationPageID != nil)

        Menu {
            // 1. In-Place Translation
            Button {
                if isTranslatingThisPage {
                    clearInPlaceTranslation()
                } else {
                    startInPlaceTranslation(for: doc, page: currentPage)
                }
            } label: {
                Label(
                    isTranslatingThisPage ? "Yerinde Çeviriyi Kapat" : "Sayfayı Yerinde Çevir",
                    systemImage: isTranslatingThisPage ? "eye.slash" : "globe"
                )
            }

            Button {
                canvasController.saveNow()
                onStartRegionTranslate()
            } label: {
                Label("Bölge Seçerek Çevir", systemImage: "crop")
            }

            Divider()

            // 2. Mini University Portal Browser & PC Wi-Fi Bridge
            Button {
                onTogglePortalBrowser()
            } label: {
                Label(
                    isPortalBrowserOpen ? "Üniversite Portalını Kapat" : "Mini Tarayıcı (Üniversite Portalı)",
                    systemImage: "graduationcap"
                )
            }

            Button {
                canvasController.saveNow()
                onOpenLocalBridge()
            } label: {
                Label(
                    isLocalBridgeRunning ? "PC ile Bağlan (Wi-Fi • Aktif)" : "PC ile Bağlan (Wi-Fi)",
                    systemImage: "wifi"
                )
            }

            Divider()

            // 3. Page Size, Template, Spacing & Color Customizer
            Button {
                canvasController.saveNow()
                activeSheet = .templateCustomizer
            } label: {
                Label("Sayfa Şablonunu ve Boyutunu Değiştir...", systemImage: "square.grid.3x3")
            }

            Button {
                duplicatePage(currentPage, at: safeIndex, in: doc)
            } label: {
                Label("Sayfayı Çoğalt", systemImage: "plus.square.on.square")
            }

            Divider()

            Button(role: .destructive) {
                showClearConfirmation = true
            } label: {
                Label("Sayfayı Temizle", systemImage: "eraser")
            }

            if doc.pages.count > 1 {
                Button(role: .destructive) {
                    deletePage(currentPage, in: doc)
                } label: {
                    Label("Sayfayı Sil", systemImage: "trash")
                }
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                if compact {
                    Image(systemName: "doc.text")
                        .font(.subheadline.weight(.medium))
                        .frame(width: 26, height: 26)
                        .foregroundStyle((isTranslatingThisPage || isPortalBrowserOpen) ? Color.accentColor : Color.primary)
                } else {
                    Image(systemName: "doc.text")
                        .font(.body.weight(.medium))
                        .frame(width: 30, height: 30)
                }

                if isLocalBridgeRunning {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 8, height: 8)
                        .overlay(
                            Circle()
                                .stroke(Color(uiColor: .systemBackground), lineWidth: 1.5)
                        )
                        .offset(x: 1, y: -1)
                }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint((isTranslatingThisPage || isPortalBrowserOpen) ? Color.accentColor : nil)
        .help("Sayfa Araçları (Yerinde Çeviri, Mini Tarayıcı, PC ile Bağlan)")
    }

    // MARK: - Reusable Subviews

    @ViewBuilder
    private func pageSwitcherPill(doc: NoteDocument, safeIndex: Int, compact: Bool = false) -> some View {
        HStack(spacing: compact ? 2 : 4) {
            Button {
                canvasController.requestFocus()
                if safeIndex > 0 {
                    jumpToPage(safeIndex - 1, in: doc)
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
                    jumpToPage(safeIndex + 1, in: doc)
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
                addNewPage(after: safeIndex, scrollToNew: true)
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
        NotebookUndoRedoButtonsView(controller: canvasController)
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
                Label("Sayfaya Sığdır", systemImage: "arrow.up.left.and.arrow.down.right")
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

    private func jumpToPage(_ index: Int, in doc: NoteDocument) {
        let clamped = min(max(index, 0), max(doc.pages.count - 1, 0))
        canvasController.saveNow()
        canvasController.scrollToPage(clamped, animated: true)
    }

    private func startInPlaceTranslation(for doc: NoteDocument, page: NotebookPage) {
        canvasController.saveNow()
        isExtractingInPlace = true

        Task {
            let positioned = await LocalTextExtractor.extractPositionedBlocksForNotebook(
                document: doc,
                pageID: page.id,
                store: store
            )
            isExtractingInPlace = false

            if let positioned, !positioned.blocks.isEmpty {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showInPlaceTranslation = true
                    inPlaceTranslationData = positioned
                    inPlaceTranslationPageID = page.id
                }
            } else {
                inPlaceNoticeMessage = "Bu sayfada yerinde çevrilecek okunabilir metin bulunamadı."
            }
        }
    }

    private func clearInPlaceTranslation() {
        canvasController.clearInPlaceTranslation()
        withAnimation(.easeInOut(duration: 0.16)) {
            inPlaceTranslationPageID = nil
            inPlaceTranslationData = nil
            showInPlaceTranslation = true
        }
    }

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

    private func handleScreenshotAction(rect: CGRect, overlaySize: CGSize, share: Bool) {
        canvasController.saveNow()
        let viewportImage = canvasController.captureViewportSnapshot()
        toolPickerManager.exitScreenshotMode()

        guard let viewportImage,
              let cropped = PageSnapshotRenderer.cropViewportImage(
                  viewportImage,
                  rectInView: rect,
                  viewSize: overlaySize
              ) else {
            return
        }

        if share {
            activeSheet = .shareImage(SharedImageItem(image: cropped))
        } else {
            PageImageClipboard.shared.copy(image: cropped)
            let haptic = UINotificationFeedbackGenerator()
            haptic.notificationOccurred(.success)
            withAnimation(.easeInOut(duration: 0.18)) {
                screenshotToastMessage = "Ekran görüntüsü panoya kopyalandı ✓"
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    screenshotToastMessage = nil
                }
            }
        }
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

    private func addNewPage(after index: Int, scrollToNew: Bool = false) {
        canvasController.saveNow()
        if let created = store.addPage(to: documentID, after: index) {
            if scrollToNew {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    canvasController.scrollToPage(id: created.id, animated: true)
                }
            }
        }
    }

    private func duplicatePage(_ page: NotebookPage, at index: Int, in doc: NoteDocument) {
        canvasController.saveNow()
        if let copy = store.duplicatePage(pageID: page.id, in: doc.id) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                canvasController.scrollToPage(id: copy.id, animated: true)
            }
        }
    }

    private func deletePage(_ page: NotebookPage, in doc: NoteDocument) {
        guard doc.pages.count > 1 else { return }
        if inPlaceTranslationPageID == page.id {
            clearInPlaceTranslation()
        }
        if let deletedIndex = doc.pages.firstIndex(where: { $0.id == page.id }) {
            let currentIdx = canvasController.currentPageIndex
            store.deletePage(pageID: page.id, from: doc.id)
            let newCount = max(doc.pages.count - 1, 1)
            let targetIdx: Int
            if currentIdx >= newCount {
                targetIdx = newCount - 1
            } else if deletedIndex < currentIdx {
                targetIdx = max(currentIdx - 1, 0)
            } else {
                targetIdx = currentIdx
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                canvasController.scrollToPage(targetIdx, animated: false)
            }
        }
    }
}

/// Isolated undo/redo buttons view so `canUndo`/`canRedo` changes after lifting the pencil
/// never re-evaluate `NotebookEditorView`'s `ScrollView` or disturb zoom/scroll position.
private struct NotebookUndoRedoButtonsView: View {
    let controller: NotebookCanvasController

    var body: some View {
        HStack(spacing: 2) {
            Button {
                controller.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .frame(width: 26, height: 26)
            }
            .disabled(!controller.canUndo)
            .help("Geri Al")

            Button {
                controller.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .frame(width: 26, height: 26)
            }
            .disabled(!controller.canRedo)
            .help("Yinele")
        }
    }
}
