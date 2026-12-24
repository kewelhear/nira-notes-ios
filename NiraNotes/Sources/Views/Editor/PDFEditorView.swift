import SwiftUI
import UIKit

struct PDFEditorView: View {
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

    @State private var showClearConfirmation: Bool = false
    @State private var showRenameAlert: Bool = false
    @State private var showGoToPageAlert: Bool = false
    @State private var showPageManager: Bool = false
    @State private var directInsertRequest: PDFPageInsertionRequest?
    @State private var isInsertingDirectPage: Bool = false
    @State private var renameText: String = ""
    @State private var pageJumpText: String = ""
    @State private var controller = PDFEditorController()

    // In-place page overlay translation state
    @State private var isExtractingInPlace: Bool = false
    @State private var inPlaceTranslationPageIndex: Int?
    @State private var inPlaceTranslationData: PositionedPageText?
    @State private var showInPlaceTranslation: Bool = true
    @State private var inPlaceNoticeMessage: String?

    @State private var isExportingPDF: Bool = false
    @State private var exportedPDFItem: ExportedPDFItem?
    @State private var sharedScreenshotItem: SharedImageItem?
    @State private var screenshotToastMessage: String?
    @State private var exportErrorMessage: String?

    private var document: NoteDocument? {
        store.document(for: documentID)
    }

    private var isActivePane: Bool {
        toolPickerManager.activePane == paneSlot
    }

    var body: some View {
        Group {
            if let doc = document, let pdfURL = store.pdfURL(for: doc) {
                ZStack {
                    VStack(spacing: 0) {
                        if isSplitMode {
                            compactSplitToolbar(doc: doc)
                            Divider()
                        } else {
                            fullTopToolbar(doc: doc)
                            Divider()
                            if toolPickerManager.isToolPickerVisible {
                                CustomDrawingToolbarView(manager: toolPickerManager)
                            }
                        }

                        ZStack(alignment: .top) {
                            PDFAnnotationCanvasView(
                                documentID: doc.id,
                                pdfURL: pdfURL,
                                pdfRevision: doc.pdfRevision,
                                initialPageIndex: doc.lastViewedPageIndex,
                                pencilOnlyMode: store.pencilOnlyMode,
                                scrollMode: scrollMode,
                                paneSlot: paneSlot,
                                toolPickerManager: toolPickerManager,
                                store: store,
                                controller: controller,
                                onRequestAddPageAtEnd: {
                                    controller.saveAll()
                                    let count = max(controller.pageCount, doc.pageCount)
                                    directInsertRequest = PDFPageInsertionRequest(
                                        insertionIndex: count,
                                        referencePageIndex: max(count - 1, 0),
                                        descriptionText: "Belgenin sonuna yeni sayfa eklenecek"
                                    )
                                }
                            )
                            .ignoresSafeArea(.container, edges: .bottom)

                            // Floating control bar for native in-place translation layer inside the target PDF page
                            if let targetPageIndex = inPlaceTranslationPageIndex,
                               let translationData = inPlaceTranslationData {
                                InPlaceTranslationControlBar(
                                    positionedPage: translationData,
                                    aiSettings: aiSettings,
                                    showTranslated: $showInPlaceTranslation,
                                    onBlocksTranslated: { blocks in
                                        controller.setInPlaceTranslation(
                                            pageIndex: targetPageIndex,
                                            blocks: blocks,
                                            visible: showInPlaceTranslation
                                        )
                                    },
                                    onDismiss: {
                                        clearInPlaceTranslation()
                                    }
                                )
                                .id(targetPageIndex)
                                .zIndex(20)
                            }

                            if isRegionTranslateActive {
                                RegionTranslationOverlayView(
                                    targetLanguage: aiSettings.targetTranslationLanguage,
                                    onRegionSelected: { rect, overlaySize in
                                        captureAndEmitRegion(
                                            rect: rect,
                                            overlaySize: overlaySize,
                                            label: "\(doc.title) • Sayfa \(controller.currentPageIndex + 1)"
                                        )
                                    },
                                    onTranslateFullPage: {
                                        onCancelRegionTranslate()
                                        startInPlaceTranslation(for: doc)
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
                                        Text("Sayfa metni analiz ediliyor...")
                                            .font(.subheadline.weight(.semibold))
                                    }
                                    .padding(.horizontal, 24)
                                    .padding(.vertical, 18)
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                            }
                        }
                    }

                    if isExportingPDF || isInsertingDirectPage {
                        busyProgressOverlay(
                            title: isInsertingDirectPage ? "Yeni sayfa ekleniyor..." : "PDF hazırlanıyor..."
                        )
                    }
                }
                .background(Color(uiColor: .systemGroupedBackground))
                .sheet(isPresented: $showPageManager) {
                    PDFPageManagerView(
                        documentID: doc.id,
                        pdfURL: pdfURL,
                        currentPageIndex: controller.currentPageIndex,
                        store: store,
                        onSelectPage: { index in
                            controller.goToPage(index)
                        },
                        onMutationCompleted: { scrollToIdx in
                            clearInPlaceTranslation()
                            let freshRevision = store.document(for: doc.id)?.pdfRevision ?? doc.pdfRevision
                            controller.reloadAfterMutation(
                                documentID: doc.id,
                                pdfURL: pdfURL,
                                revision: freshRevision,
                                scrollToPageIndex: scrollToIdx
                            )
                        }
                    )
                }
                .sheet(item: $directInsertRequest) { request in
                    PDFAddPageSheetView(
                        request: request,
                        onConfirm: { selectedStyle in
                            insertDirectTemplatePage(
                                doc: doc,
                                pdfURL: pdfURL,
                                request: request,
                                style: selectedStyle
                            )
                        }
                    )
                }
                .sheet(item: $exportedPDFItem) { item in
                    ActivityShareSheet(items: [item.url])
                        .ignoresSafeArea()
                }
                .sheet(item: $sharedScreenshotItem) { item in
                    ActivityShareSheet(items: [item.image])
                        .ignoresSafeArea()
                }
                .confirmationDialog(
                    "Sayfa Notlarını Temizle",
                    isPresented: $showClearConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Bu Sayfadaki Çizimleri Sil", role: .destructive) {
                        controller.clearCurrentPage()
                    }
                    Button("Vazgeç", role: .cancel) {}
                } message: {
                    Text("Orijinal PDF korunur; yalnızca bu sayfadaki çizim katmanı silinir.")
                }
                .alert("PDF Belgesini Yeniden Adlandır", isPresented: $showRenameAlert) {
                    TextField("Belge adı", text: $renameText)
                    Button("Kaydet") {
                        store.renameDocument(doc.id, to: renameText)
                    }
                    Button("Vazgeç", role: .cancel) {}
                }
                .alert("Sayfaya Git", isPresented: $showGoToPageAlert) {
                    TextField("Sayfa numarası (1 - \(controller.pageCount))", text: $pageJumpText)
                        .keyboardType(.numberPad)
                    Button("Git") {
                        if let pageNumber = Int(pageJumpText.trimmingCharacters(in: .whitespacesAndNewlines)),
                           pageNumber >= 1,
                           pageNumber <= controller.pageCount {
                            controller.goToPage(pageNumber - 1)
                        }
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
                .onAppear {
                    publishPaneContext(for: doc)
                }
                .onChange(of: controller.currentPageIndex) { _, _ in
                    publishPaneContext(for: doc)
                }
                .onChange(of: showInPlaceTranslation) { _, newValue in
                    controller.setInPlaceTranslationVisible(newValue)
                }
                .onChange(of: controller.pageCount) { _, _ in
                    publishPaneContext(for: doc)
                }
                .onChange(of: doc.title) { _, _ in
                    publishPaneContext(for: doc)
                }
            } else {
                ContentUnavailableView(
                    "PDF Dosyası Bulunamadı",
                    systemImage: "doc.text.magnifyingglass",
                    description: Text("PDF dosyası yerel depolamada bulunamadı.")
                )
            }
        }
        .onDisappear {
            controller.saveAll()
            store.flushPendingDrawingWrites()
            store.updateLastViewedPage(documentID: documentID, pageIndex: controller.currentPageIndex)
            store.touchDocument(documentID)
            store.refreshThumbnailNow(for: documentID, bumpVersion: true)
        }
    }

    // MARK: - Full Single-Pane Toolbar

    @ViewBuilder
    private func fullTopToolbar(doc: NoteDocument) -> some View {
        HStack(spacing: 8) {
            Button {
                controller.saveAll()
                store.updateLastViewedPage(documentID: doc.id, pageIndex: controller.currentPageIndex)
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
                    Image(systemName: "doc.richtext")
                        .foregroundStyle(Color.red)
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

            pageControlsPill()

            // Sayfaları Yönet / Genel Bakış (PDF Page Overview & Reorder Grid)
            Button {
                controller.saveAll()
                showPageManager = true
            } label: {
                Image(systemName: "square.grid.2x2")
                    .font(.body.weight(.medium))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Sayfaları Yönet / Genel Bakış")

            Spacer(minLength: 4)

            undoRedoButtons

            // Split View Toggle
            Button {
                controller.saveAll()
                onToggleSplitView()
            } label: {
                Image(systemName: "rectangle.split.2x1")
                    .font(.body.weight(.medium))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Yan Yana Split View Aç")

            // Sayfa Araçları (In-Place Translation, Mini Portal Browser, Quick Page Actions)
            pageToolsMenu(doc: doc)

            // Gemini AI Drawer Toggle
            Button {
                controller.saveAll()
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

            moreMenu(doc: doc)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - Compact Split View Pane Toolbar

    @ViewBuilder
    private func compactSplitToolbar(doc: NoteDocument) -> some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(isActivePane ? Color.accentColor : Color.clear)
                .frame(height: 3)
                .animation(.easeInOut(duration: 0.15), value: isActivePane)

            HStack(spacing: 6) {
                Button {
                    controller.requestFocus()
                    onSwitchDocument?()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.richtext")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.red)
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

                pageControlsPill(compact: true)

                Button {
                    controller.saveAll()
                    showPageManager = true
                } label: {
                    Image(systemName: "square.grid.2x2")
                        .font(.subheadline.weight(.medium))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .help("Sayfaları Yönet / Genel Bakış")

                pageToolsMenu(doc: doc, compact: true)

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

                moreMenu(doc: doc)

                if paneSlot == .secondary, let onClosePane {
                    Button {
                        controller.saveAll()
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
                controller.requestFocus()
            }
        }
    }

    // MARK: - Sayfa Araçları Menu

    @ViewBuilder
    private func pageToolsMenu(doc: NoteDocument, compact: Bool = false) -> some View {
        let isTranslating = (inPlaceTranslationPageIndex == controller.currentPageIndex)

        Menu {
            Button {
                controller.saveAll()
                showPageManager = true
            } label: {
                Label("Sayfaları Yönet / Genel Bakış", systemImage: "square.grid.2x2")
            }

            Button {
                controller.saveAll()
                let current = controller.currentPageIndex
                directInsertRequest = PDFPageInsertionRequest(
                    insertionIndex: current + 1,
                    referencePageIndex: current,
                    descriptionText: "Sayfa \(current + 1) sonrasına yeni sayfa eklenecek"
                )
            } label: {
                Label("Sonrasına Sayfa Ekle", systemImage: "doc.badge.plus")
            }

            Divider()

            Button {
                if isTranslating {
                    clearInPlaceTranslation()
                } else {
                    startInPlaceTranslation(for: doc)
                }
            } label: {
                Label(
                    isTranslating ? "Yerinde Çeviriyi Kapat" : "Sayfayı Yerinde Çevir",
                    systemImage: isTranslating ? "eye.slash" : "globe"
                )
            }

            Button {
                controller.saveAll()
                onStartRegionTranslate()
            } label: {
                Label("Bölge Seçerek Çevir", systemImage: "crop")
            }

            Divider()

            Button {
                onTogglePortalBrowser()
            } label: {
                Label(
                    isPortalBrowserOpen ? "Üniversite Portalını Kapat" : "Mini Tarayıcı (Üniversite Portalı)",
                    systemImage: "graduationcap"
                )
            }

            Button {
                controller.saveAll()
                onOpenLocalBridge()
            } label: {
                Label(
                    isLocalBridgeRunning ? "PC ile Bağlan (Wi-Fi • Aktif)" : "PC ile Bağlan (Wi-Fi)",
                    systemImage: "wifi"
                )
            }

            Divider()

            Button {
                controller.resetZoom()
            } label: {
                Label("Sayfaya Sığdır", systemImage: "arrow.up.left.and.arrow.down.right")
            }

            Button {
                pageJumpText = "\(controller.currentPageIndex + 1)"
                showGoToPageAlert = true
            } label: {
                Label("Sayfaya Git", systemImage: "arrow.right.doc.on.clipboard")
            }

            Divider()

            Button(role: .destructive) {
                showClearConfirmation = true
            } label: {
                Label("Sayfayı Temizle", systemImage: "eraser")
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                if compact {
                    Image(systemName: "doc.text")
                        .font(.subheadline.weight(.medium))
                        .frame(width: 26, height: 26)
                        .foregroundStyle((isTranslating || isPortalBrowserOpen) ? Color.accentColor : Color.primary)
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
        .tint((isTranslating || isPortalBrowserOpen) ? Color.accentColor : nil)
        .help("Sayfa Araçları (Yerinde Çeviri, Mini Tarayıcı, PC ile Bağlan)")
    }

    // MARK: - Reusable Subviews

    @ViewBuilder
    private func pageControlsPill(compact: Bool = false) -> some View {
        HStack(spacing: compact ? 2 : 4) {
            Button {
                controller.requestFocus()
                controller.previousPage()
            } label: {
                Image(systemName: "chevron.left")
                    .font(compact ? .caption : .subheadline)
                    .frame(width: compact ? 24 : 26, height: compact ? 24 : 26)
            }
            .disabled(controller.currentPageIndex <= 0)

            Button {
                controller.requestFocus()
                pageJumpText = "\(controller.currentPageIndex + 1)"
                showGoToPageAlert = true
            } label: {
                Text("\(controller.currentPageIndex + 1)/\(controller.pageCount)")
                    .font((compact ? Font.caption : Font.subheadline).monospacedDigit().weight(.medium))
                    .padding(.horizontal, compact ? 5 : 7)
                    .padding(.vertical, 3)
            }

            Button {
                controller.requestFocus()
                controller.nextPage()
            } label: {
                Image(systemName: "chevron.right")
                    .font(compact ? .caption : .subheadline)
                    .frame(width: compact ? 24 : 26, height: compact ? 24 : 26)
            }
            .disabled(controller.currentPageIndex >= controller.pageCount - 1)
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

    @ViewBuilder
    private func moreMenu(doc: NoteDocument) -> some View {
        Menu {
            if isSplitMode, let onSwitchDocument {
                Button {
                    controller.saveAll()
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

    private func busyProgressOverlay(title: String) -> some View {
        ZStack {
            Color.black.opacity(0.22)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text(title)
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

    private func insertDirectTemplatePage(
        doc: NoteDocument,
        pdfURL: URL,
        request: PDFPageInsertionRequest,
        style: PaperTemplateStyle
    ) {
        guard !isInsertingDirectPage else { return }
        controller.saveAll()
        isInsertingDirectPage = true

        Task {
            do {
                let result = try await store.insertTemplatePageInPDF(
                    documentID: doc.id,
                    at: request.insertionIndex,
                    referencePageIndex: request.referencePageIndex,
                    style: style
                )
                clearInPlaceTranslation()
                let freshRevision = store.document(for: doc.id)?.pdfRevision ?? (doc.pdfRevision + 1)
                controller.reloadAfterMutation(
                    documentID: doc.id,
                    pdfURL: pdfURL,
                    revision: freshRevision,
                    scrollToPageIndex: result.pageIndex
                )
            } catch {
                exportErrorMessage = error.localizedDescription
            }
            isInsertingDirectPage = false
        }
    }

    private func startInPlaceTranslation(for doc: NoteDocument) {
        controller.saveAll()
        let pageIdx = controller.currentPageIndex
        isExtractingInPlace = true

        Task {
            let positioned = await LocalTextExtractor.extractPositionedBlocksForPDF(
                document: doc,
                pageIndex: pageIdx,
                store: store
            )
            isExtractingInPlace = false

            if let positioned, !positioned.blocks.isEmpty {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showInPlaceTranslation = true
                    inPlaceTranslationData = positioned
                    inPlaceTranslationPageIndex = pageIdx
                }
            } else {
                inPlaceNoticeMessage = "Bu PDF sayfasında yerinde çevrilecek okunabilir metin bulunamadı."
            }
        }
    }

    private func clearInPlaceTranslation() {
        controller.clearInPlaceTranslation()
        withAnimation(.easeInOut(duration: 0.16)) {
            inPlaceTranslationPageIndex = nil
            inPlaceTranslationData = nil
            showInPlaceTranslation = true
        }
    }

    private func publishPaneContext(for doc: NoteDocument) {
        let currentIndex = controller.currentPageIndex
        let total = max(controller.pageCount, doc.pageCount)

        let context = EditorPaneContext(
            documentID: doc.id,
            documentTitle: doc.title,
            pageNumber: currentIndex + 1,
            totalPages: total,
            renderFullPage: { [store, controller] in
                controller.saveAll()
                guard let freshDoc = store.document(for: doc.id) else { return nil }
                return await PageSnapshotRenderer.renderPDFPage(
                    document: freshDoc,
                    pageIndex: controller.currentPageIndex,
                    store: store,
                    scale: 2.0
                )
            },
            captureViewport: { [controller] in
                controller.saveAll()
                return controller.captureViewportSnapshot()
            },
            extractPageText: { [store, controller] in
                controller.saveAll()
                guard let freshDoc = store.document(for: doc.id) else { return nil }
                return await LocalTextExtractor.extractFromPDFPage(
                    document: freshDoc,
                    pageIndex: controller.currentPageIndex,
                    store: store
                )
            }
        )
        onRegisterPaneContext(paneSlot, context)
    }

    private func captureAndEmitRegion(rect: CGRect, overlaySize: CGSize, label: String) {
        controller.saveAll()
        guard let viewportImage = controller.captureViewportSnapshot(),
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
        controller.saveAll()
        let viewportImage = controller.captureViewportSnapshot()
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
            sharedScreenshotItem = SharedImageItem(image: cropped)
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
        controller.saveAll()
        isExportingPDF = true

        Task {
            do {
                let url = try await PDFExporter.export(document: doc, store: store)
                isExportingPDF = false
                exportedPDFItem = ExportedPDFItem(url: url)
            } catch {
                isExportingPDF = false
                exportErrorMessage = error.localizedDescription
            }
        }
    }
}
