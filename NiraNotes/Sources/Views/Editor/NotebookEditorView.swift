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
    let isPortalBrowserOpen: Bool
    let isRegionTranslateActive: Bool
    @Bindable var toolPickerManager: WorkspaceToolPickerManager
    let onClose: () -> Void
    let onToggleSplitView: () -> Void
    let onToggleGeminiDrawer: () -> Void
    let onTogglePortalBrowser: () -> Void
    let onStartRegionTranslate: () -> Void
    let onRegisterPaneContext: (EditorPaneSlot, EditorPaneContext) -> Void
    let onRegionCaptured: (UIImage, String) -> Void
    let onCancelRegionTranslate: () -> Void
    var onSwitchDocument: (() -> Void)? = nil
    var onClosePane: (() -> Void)? = nil

    @State private var currentPageIndex: Int = 0
    @State private var zoomScale: CGFloat = 1.0
    @State private var gestureBaseZoom: CGFloat?
    @State private var scrollTargetPageID: UUID?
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
    @State private var inPlaceNoticeMessage: String?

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
            guard !didPerformInitialAppear else { return }
            didPerformInitialAppear = true
            if let doc = document {
                let idx = min(doc.lastViewedPageIndex, max(doc.pages.count - 1, 0))
                currentPageIndex = idx
                if idx < doc.pages.count {
                    canvasController.activePageID = doc.pages[idx].id
                    if idx > 0 {
                        scrollTargetPageID = doc.pages[idx].id
                    }
                }
                publishPaneContext(for: doc, pageIndex: idx)
            }
        }
        .onDisappear {
            canvasController.saveNow()
            store.flushPendingDrawingWrites()
            store.updateLastViewedPage(documentID: documentID, pageIndex: currentPageIndex)
            store.touchDocument(documentID)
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
                    // Continuous Vertical Scrolling Notebook Feed with fixed 2D axes
                    // (never dynamically switches axes so UIScrollView is never recreated during zoom/draw)
                    GeometryReader { geo in
                        let baseWidth = max(min(geo.size.width - 36, 920), 260)
                        let renderedPageWidth = baseWidth * zoomScale
                        let renderedPageHeight = renderedPageWidth / doc.pageOrientation.aspectRatio

                        ScrollViewReader { proxy in
                            ScrollView([.vertical, .horizontal], showsIndicators: true) {
                                LazyVStack(spacing: 28) {
                                    ForEach(doc.pages) { page in
                                        let index = doc.pages.firstIndex(where: { $0.id == page.id }) ?? 0
                                        let isCanvasWindow = abs(index - safeIndex) <= 1

                                        VStack(spacing: 8) {
                                            // Page header badge
                                            HStack(spacing: 8) {
                                                Text("Sayfa \(index + 1) / \(doc.pages.count)")
                                                    .font(.caption.monospacedDigit().weight(.semibold))
                                                    .foregroundStyle(index == safeIndex ? Color.accentColor : Color.secondary)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 3)
                                                    .background(
                                                        Capsule()
                                                            .fill(index == safeIndex
                                                                  ? Color.accentColor.opacity(0.14)
                                                                  : Color(uiColor: .secondarySystemFill))
                                                    )
                                                Spacer()
                                            }
                                            .frame(width: renderedPageWidth)

                                            // Page canvas or lightweight static preview
                                            ZStack {
                                                if isCanvasWindow {
                                                    NotebookCanvasView(
                                                        documentID: doc.id,
                                                        pageID: page.id,
                                                        drawingURL: store.notebookDrawingURL(documentID: doc.id, pageID: page.id),
                                                        paperColor: doc.paperColor,
                                                        paperTemplate: doc.paperTemplate,
                                                        orientation: doc.pageOrientation,
                                                        pencilOnlyMode: store.pencilOnlyMode,
                                                        paneSlot: paneSlot,
                                                        toolPickerManager: toolPickerManager,
                                                        store: store,
                                                        controller: canvasController,
                                                        onPageBecameActive: { activeID in
                                                            activatePage(pageID: activeID, in: doc)
                                                        },
                                                        saveDrawing: { pageID, drawing in
                                                            store.saveNotebookDrawing(drawing, documentID: doc.id, pageID: pageID)
                                                        }
                                                    )
                                                } else {
                                                    StaticNotebookPagePreviewView(
                                                        document: doc,
                                                        pageID: page.id,
                                                        store: store
                                                    )
                                                    .contentShape(Rectangle())
                                                    .onTapGesture {
                                                        activatePage(pageID: page.id, in: doc)
                                                    }
                                                }

                                                // Direct In-Place Translation Overlay right on top of this page
                                                if inPlaceTranslationPageID == page.id,
                                                   let translationData = inPlaceTranslationData {
                                                    InPlaceTranslationOverlayView(
                                                        positionedPage: translationData,
                                                        pageBackgroundColor: doc.paperColor.swiftUIColor,
                                                        pageTextColor: doc.paperColor.isDark ? Color.white : Color.black,
                                                        sourceLabel: "\(doc.title) • Sayfa \(index + 1)",
                                                        aiSettings: aiSettings,
                                                        onDismiss: {
                                                            clearInPlaceTranslation()
                                                        }
                                                    )
                                                }
                                            }
                                            .frame(width: renderedPageWidth, height: renderedPageHeight)
                                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                            .shadow(color: Color.black.opacity(0.12), radius: 8, x: 0, y: 3)
                                            .onAppear {
                                                // Gently track visible page when scrolling through multi-page notebooks
                                                if abs(index - currentPageIndex) >= 2 {
                                                    DispatchQueue.main.async {
                                                        currentPageIndex = index
                                                        canvasController.activePageID = page.id
                                                    }
                                                }
                                            }
                                        }
                                        .id(page.id)
                                    }

                                    // Bottom "Yeni Sayfa Ekle (+)" Card Button
                                    Button {
                                        addNewPage(after: doc.pages.count - 1, scrollToNew: true)
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "plus.circle.fill")
                                                .font(.title3)
                                            Text("Yeni Sayfa Ekle")
                                                .font(.subheadline.weight(.semibold))
                                        }
                                        .foregroundStyle(Color.accentColor)
                                        .frame(width: min(renderedPageWidth, 340))
                                        .padding(.vertical, 14)
                                        .background(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .fill(Color.accentColor.opacity(0.10))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                        .strokeBorder(
                                                            Color.accentColor.opacity(0.30),
                                                            style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                                                        )
                                                )
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.top, 4)
                                    .padding(.bottom, 48)
                                }
                                .frame(minWidth: geo.size.width)
                                .padding(.vertical, 18)
                                .padding(.horizontal, 16)
                            }
                            .scrollBounceBehavior(.basedOnSize)
                            .simultaneousGesture(
                                MagnificationGesture()
                                    .onChanged { value in
                                        if gestureBaseZoom == nil {
                                            gestureBaseZoom = zoomScale
                                        }
                                        let base = gestureBaseZoom ?? zoomScale
                                        zoomScale = min(max(base * value, 0.70), 2.50)
                                    }
                                    .onEnded { _ in
                                        gestureBaseZoom = nil
                                    }
                            )
                            .onChange(of: scrollTargetPageID) { _, targetID in
                                guard let targetID else { return }
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    proxy.scrollTo(targetID, anchor: .top)
                                }
                                DispatchQueue.main.async {
                                    scrollTargetPageID = nil
                                }
                            }
                        }
                    }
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
                                onCancelRegionTranslate()
                                startInPlaceTranslation(for: doc, page: currentPage)
                            },
                            onCancel: {
                                onCancelRegionTranslate()
                            }
                        )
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
                    currentPageIndex: $currentPageIndex,
                    store: store,
                    onAddPage: {
                        addNewPage(after: safeIndex, scrollToNew: true)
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
        .onChange(of: currentPageIndex) { _, newValue in
            let clamped = min(max(newValue, 0), max(doc.pages.count - 1, 0))
            if clamped < doc.pages.count {
                canvasController.activePageID = doc.pages[clamped].id
            }
            // Do NOT mutate @Observable store.documents here (deferred to onDisappear/onClose)
            publishPaneContext(for: doc, pageIndex: clamped)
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

            // 2. Mini University Portal Browser
            Button {
                onTogglePortalBrowser()
            } label: {
                Label(
                    isPortalBrowserOpen ? "Üniversite Portalını Kapat" : "Mini Tarayıcı (Üniversite Portalı)",
                    systemImage: "graduationcap"
                )
            }

            Divider()

            // 3. Quick Page Actions
            Menu {
                ForEach(PaperTemplate.allCases) { template in
                    Button {
                        store.updateNotebookPaper(documentID: doc.id, template: template)
                    } label: {
                        Label(
                            template.displayName,
                            systemImage: doc.paperTemplate == template ? "checkmark" : template.systemImage
                        )
                    }
                }
            } label: {
                Label("Sayfa Şablonunu Değiştir", systemImage: "square.grid.3x3")
            }

            Menu {
                ForEach(PaperColor.allCases) { color in
                    Button {
                        store.updateNotebookPaper(documentID: doc.id, color: color)
                    } label: {
                        Label(
                            color.displayName,
                            systemImage: doc.paperColor == color ? "checkmark.circle.fill" : "circle.fill"
                        )
                    }
                }
            } label: {
                Label("Kağıt Rengini Değiştir", systemImage: "paintpalette")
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
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint((isTranslatingThisPage || isPortalBrowserOpen) ? Color.accentColor : nil)
        .help("Sayfa Araçları (Yerinde Çeviri, Mini Tarayıcı, Hızlı İşlemler)")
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
                withAnimation(.easeInOut(duration: 0.2)) {
                    zoomScale = 1.0
                }
            } label: {
                Label("Yakınlaştırmayı Sıfırla (\(Int((zoomScale * 100).rounded()))%)", systemImage: "arrow.up.left.and.arrow.down.right")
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

    private func activatePage(pageID: UUID, in doc: NoteDocument) {
        guard let idx = doc.pages.firstIndex(where: { $0.id == pageID }) else { return }
        if canvasController.activePageID != pageID {
            canvasController.activePageID = pageID
        }
        if currentPageIndex != idx {
            DispatchQueue.main.async {
                currentPageIndex = idx
            }
        }
    }

    private func jumpToPage(_ index: Int, in doc: NoteDocument) {
        let clamped = min(max(index, 0), max(doc.pages.count - 1, 0))
        canvasController.saveNow()
        currentPageIndex = clamped
        if clamped < doc.pages.count {
            let pageID = doc.pages[clamped].id
            canvasController.activePageID = pageID
            scrollTargetPageID = pageID
        }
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
                    inPlaceTranslationData = positioned
                    inPlaceTranslationPageID = page.id
                }
            } else {
                inPlaceNoticeMessage = "Bu sayfada yerinde çevrilecek okunabilir metin bulunamadı."
            }
        }
    }

    private func clearInPlaceTranslation() {
        withAnimation(.easeInOut(duration: 0.16)) {
            inPlaceTranslationPageID = nil
            inPlaceTranslationData = nil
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
            currentPageIndex = index + 1
            canvasController.activePageID = created.id
            if scrollToNew {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    scrollTargetPageID = created.id
                }
            }
        }
    }

    private func duplicatePage(_ page: NotebookPage, at index: Int, in doc: NoteDocument) {
        canvasController.saveNow()
        if let copy = store.duplicatePage(pageID: page.id, in: doc.id) {
            currentPageIndex = index + 1
            canvasController.activePageID = copy.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                scrollTargetPageID = copy.id
            }
        }
    }

    private func deletePage(_ page: NotebookPage, in doc: NoteDocument) {
        guard doc.pages.count > 1 else { return }
        if inPlaceTranslationPageID == page.id {
            clearInPlaceTranslation()
        }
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
