import SwiftUI
import Translation
import UIKit
import UniformTypeIdentifiers
import VisionKit

private enum EditorModalSheet: Identifiable {
    case switchPane(EditorPaneSlot)
    case settings
    case photoLibrary
    case documentScanner
    case localBridge

    var id: String {
        switch self {
        case .switchPane(let slot): return "switchPane-\(slot.rawValue)"
        case .settings: return "settings"
        case .photoLibrary: return "photoLibrary"
        case .documentScanner: return "documentScanner"
        case .localBridge: return "localBridge"
        }
    }
}

/// Non-observing reference registry for pane capture/translation closures so registering a pane
/// never triggers full-tree SwiftUI body re-evaluation or `updateUIView` storms.
@MainActor
private final class PaneContextRegistry {
    private var contexts: [EditorPaneSlot: EditorPaneContext] = [:]

    func register(_ context: EditorPaneContext, for slot: EditorPaneSlot) {
        contexts[slot] = context
    }

    func context(for slot: EditorPaneSlot) -> EditorPaneContext? {
        contexts[slot]
    }

    func activeContext(isSplitView: Bool, activePane: EditorPaneSlot) -> EditorPaneContext? {
        if isSplitView {
            return contexts[activePane] ?? contexts[.primary]
        }
        return contexts[.primary]
    }
}

struct DocumentEditorContainerView: View {
    let document: NoteDocument
    @Bindable var store: LibraryStore
    @Bindable var aiSettings: AISettingsStore
    @Bindable var appSettings: AppSettingsStore
    let onClose: () -> Void

    @State private var primaryDocumentID: UUID
    @State private var secondaryDocumentID: UUID?
    @State private var isSplitViewActive: Bool = false
    @State private var splitRatio: CGFloat = 0.50
    @State private var dragStartRatio: CGFloat?
    @State private var activeModalSheet: EditorModalSheet?
    @State private var showImageFileImporter: Bool = false
    @State private var toolPickerManager = WorkspaceToolPickerManager()
    @State private var bridgeServer = LocalBridgeServer.shared

    // Right-Side Drawers: Gemini AI & University Portal Mini Browser
    @State private var isGeminiDrawerOpen: Bool = false
    @State private var isPortalBrowserOpen: Bool = false
    @State private var portalWidthRatio: CGFloat = 0.46
    @State private var portalDragStartWidth: CGFloat?
    @State private var drawerContextVersion: Int = 0

    // On-device Apple Translation + Vision OCR state (for cropped region translation)
    @State private var regionTranslatePane: EditorPaneSlot?
    @State private var regionTranslationText: String = ""
    @State private var isRegionTranslationPresented: Bool = false
    @State private var isExtractingText: Bool = false
    @State private var extractionProgressLabel: String = "Metin çıkarılıyor..."
    @State private var translationNoticeMessage: String?

    @State private var paneContextRegistry = PaneContextRegistry()

    private let minSplitRatio: CGFloat = 0.30
    private let maxSplitRatio: CGFloat = 0.70
    private let dividerWidth: CGFloat = 14

    init(
        document: NoteDocument,
        store: LibraryStore,
        aiSettings: AISettingsStore,
        appSettings: AppSettingsStore,
        onClose: @escaping () -> Void
    ) {
        self.document = document
        self.store = store
        self.aiSettings = aiSettings
        self.appSettings = appSettings
        self.onClose = onClose
        _primaryDocumentID = State(initialValue: document.id)
    }

    private var activePaneContext: EditorPaneContext? {
        _ = drawerContextVersion
        return paneContextRegistry.activeContext(
            isSplitView: isSplitViewActive,
            activePane: toolPickerManager.activePane
        )
    }

    private var targetPaneSlotForTools: EditorPaneSlot {
        if isSplitViewActive, secondaryDocumentID != nil, toolPickerManager.activePane == .secondary {
            return .secondary
        }
        return .primary
    }

    var body: some View {
        GeometryReader { outerGeometry in
            ZStack(alignment: .trailing) {
                // Main Editor Workspace (Single Pane or Split View)
                Group {
                    if isSplitViewActive {
                        splitWorkspaceView
                    } else {
                        paneEditor(for: primaryDocumentID, slot: .primary, isSplitMode: false)
                            .id("single-\(primaryDocumentID.uuidString)")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Non-blocking Right-Side Gemini AI Drawer (Gemini Web + API Assistant)
                if isGeminiDrawerOpen {
                    let drawerWidth = min(max(outerGeometry.size.width * 0.44, 370), 500)
                    GeminiAssistantDrawerView(
                        aiSettings: aiSettings,
                        activePaneContext: activePaneContext,
                        onOpenSettings: {
                            activeModalSheet = .settings
                        },
                        onClose: {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                isGeminiDrawerOpen = false
                            }
                        }
                    )
                    .frame(width: min(drawerWidth, outerGeometry.size.width - 24))
                    .transition(.move(edge: .trailing))
                    .zIndex(20)
                }

                // Non-blocking Resizable Right-Side Mini University Portal Browser
                if isPortalBrowserOpen {
                    let totalW = max(outerGeometry.size.width, 320)
                    let computedWidth = min(max(totalW * portalWidthRatio, 360), totalW - 48)
                    HStack(spacing: 0) {
                        // Left resize drag handle
                        ZStack {
                            Color(uiColor: .systemGroupedBackground).opacity(0.95)
                            Capsule()
                                .fill(Color.secondary.opacity(0.55))
                                .frame(width: 4, height: 42)
                        }
                        .frame(width: 14)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 1)
                                .onChanged { value in
                                    if portalDragStartWidth == nil {
                                        portalDragStartWidth = computedWidth
                                    }
                                    let baseW = portalDragStartWidth ?? computedWidth
                                    let newW = baseW - value.translation.width
                                    portalWidthRatio = min(max(newW / totalW, 0.34), 0.78)
                                }
                                .onEnded { _ in
                                    portalDragStartWidth = nil
                                }
                        )

                        UniversityPortalBrowserView(
                            appSettings: appSettings,
                            store: store,
                            onImportedPDF: { importedDoc in
                                // Offer seamless Split View opening if desired; keep user notified
                                if isSplitViewActive && secondaryDocumentID == nil {
                                    secondaryDocumentID = importedDoc.id
                                }
                            },
                            onClose: {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    isPortalBrowserOpen = false
                                }
                            }
                        )
                    }
                    .frame(width: computedWidth)
                    .transition(.move(edge: .trailing))
                    .zIndex(21)
                }

                // On-device text extraction / OCR progress overlay
                if isExtractingText {
                    ZStack {
                        Color.black.opacity(0.22)
                            .ignoresSafeArea()
                        VStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.large)
                            Text(extractionProgressLabel)
                                .font(.subheadline.weight(.semibold))
                        }
                        .padding(.horizontal, 26)
                        .padding(.vertical, 20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .zIndex(25)
                }
            }
        }
        // Native Apple system translation popover for cropped region OCR text
        .translationPresentation(
            isPresented: $isRegionTranslationPresented,
            text: regionTranslationText
        )
        .sheet(item: $activeModalSheet) { sheet in
            switch sheet {
            case .switchPane(let slot):
                NavigationStack {
                    SplitViewDocumentPickerView(
                        store: store,
                        excludedDocumentID: slot == .primary ? secondaryDocumentID : primaryDocumentID,
                        title: slot == .primary ? "Sol Panel Belgesi Seç" : "Sağ Panel Belgesi Seç",
                        showsCloseButton: true,
                        onSelect: { selectedDoc in
                            if slot == .primary {
                                primaryDocumentID = selectedDoc.id
                            } else {
                                secondaryDocumentID = selectedDoc.id
                            }
                            toolPickerManager.activePane = slot
                            activeModalSheet = nil
                        },
                        onClose: {
                            activeModalSheet = nil
                        }
                    )
                }
                .presentationDetents([.medium, .large])

            case .settings:
                SettingsView(
                    appSettings: appSettings,
                    store: store,
                    aiSettings: aiSettings
                )

            case .photoLibrary:
                PhotosLibraryPickerView(
                    selectionLimit: 10,
                    onImagesPicked: { images in
                        activeModalSheet = nil
                        toolPickerManager.insertImagesIntoActivePane(images)
                    },
                    onCancel: {
                        activeModalSheet = nil
                    }
                )
                .ignoresSafeArea()

            case .documentScanner:
                DocumentCameraScannerView(
                    onPagesScanned: { scannedImages in
                        activeModalSheet = nil
                        toolPickerManager.insertImagesIntoActivePane(scannedImages)
                    },
                    onCancel: {
                        activeModalSheet = nil
                    },
                    onError: { message in
                        activeModalSheet = nil
                        translationNoticeMessage = "Belge tarama başlatılamadı: \(message)"
                    }
                )
                .ignoresSafeArea()

            case .localBridge:
                LocalBridgeSheetView(
                    bridgeServer: bridgeServer,
                    activeTargetLabel: activePaneContext?.pageLabel,
                    onDismiss: {
                        activeModalSheet = nil
                    }
                )
                .presentationDetents([.medium, .large])
            }
        }
        .fileImporter(
            isPresented: $showImageFileImporter,
            allowedContentTypes: [.png, .jpeg, .heic, .image],
            allowsMultipleSelection: true
        ) { result in
            handleImportedImageFiles(result)
        }
        .alert("Bilgi", isPresented: Binding(
            get: { translationNoticeMessage != nil },
            set: { if !$0 { translationNoticeMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) {
                translationNoticeMessage = nil
            }
        } message: {
            Text(translationNoticeMessage ?? "")
        }
        .onAppear {
            syncToolSettings()
            toolPickerManager.onRequestInsertMedia = { source in
                handleInsertMediaRequest(source)
            }
            bridgeServer.onImageReceived = { image in
                toolPickerManager.insertImagesIntoActivePane([image])
            }
            syncLocalBridgeDocumentStatus()
        }
        .onChange(of: appSettings.pencilDoubleTapAction) { _, _ in
            syncToolSettings()
        }
        .onChange(of: appSettings.drawAndHoldEnabled) { _, _ in
            syncToolSettings()
        }
        .onChange(of: toolPickerManager.activePane) { _, _ in
            syncLocalBridgeDocumentStatus()
        }
        .onChange(of: isSplitViewActive) { _, _ in
            syncLocalBridgeDocumentStatus()
        }
        .onDisappear {
            toolPickerManager.onRequestInsertMedia = nil
            toolPickerManager.hideAll()
            bridgeServer.onImageReceived = nil
            bridgeServer.clearActiveDocument()
        }
    }

    private func syncToolSettings() {
        toolPickerManager.pencilDoubleTapAction = appSettings.pencilDoubleTapAction
        toolPickerManager.drawAndHoldEnabled = appSettings.drawAndHoldEnabled
    }

    private func syncLocalBridgeDocumentStatus() {
        if let context = paneContextRegistry.activeContext(
            isSplitView: isSplitViewActive,
            activePane: toolPickerManager.activePane
        ) {
            bridgeServer.updateActiveDocument(
                title: context.documentTitle,
                pageNumber: context.pageNumber,
                totalPages: context.totalPages
            )
        } else if let primaryDoc = store.document(for: primaryDocumentID) {
            bridgeServer.updateActiveDocument(
                title: primaryDoc.title,
                pageNumber: primaryDoc.lastViewedPageIndex + 1,
                totalPages: max(primaryDoc.pages.count, 1)
            )
        }
    }

    // MARK: - Split Workspace Layout

    private var splitWorkspaceView: some View {
        VStack(spacing: 0) {
            splitGlobalToolbar

            Divider()

            if toolPickerManager.isToolPickerVisible {
                CustomDrawingToolbarView(manager: toolPickerManager)
            }

            GeometryReader { geometry in
                let totalWidth = max(geometry.size.width, 1)
                let contentWidth = max(totalWidth - dividerWidth, 1)
                let leftWidth = contentWidth * splitRatio
                let rightWidth = contentWidth - leftWidth

                ZStack {
                    HStack(spacing: 0) {
                        // Primary (Left) Pane
                        paneEditor(for: primaryDocumentID, slot: .primary, isSplitMode: true)
                            .id("primary-\(primaryDocumentID.uuidString)")
                            .frame(width: leftWidth)
                            .clipped()

                        // Resizable Draggable Divider
                        splitDivider(contentWidth: contentWidth)

                        // Secondary (Right) Pane
                        Group {
                            if let secondaryID = secondaryDocumentID, store.document(for: secondaryID) != nil {
                                paneEditor(for: secondaryID, slot: .secondary, isSplitMode: true)
                                    .id("secondary-\(secondaryID.uuidString)")
                            } else {
                                SplitViewDocumentPickerView(
                                    store: store,
                                    excludedDocumentID: primaryDocumentID,
                                    title: "İkinci Panel İçin Belge Seç",
                                    showsCloseButton: true,
                                    onSelect: { selectedDoc in
                                        secondaryDocumentID = selectedDoc.id
                                        toolPickerManager.activePane = .secondary
                                    },
                                    onClose: {
                                        closeSplitView()
                                    }
                                )
                            }
                        }
                        .frame(width: rightWidth)
                        .clipped()
                    }
                    .coordinateSpace(name: "niraSplitWorkspace")

                    if dragStartRatio != nil {
                        let leftPct = Int((splitRatio * 100).rounded())
                        let rightPct = 100 - leftPct
                        Text("\(leftPct)%  |  \(rightPct)%")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                            .shadow(color: .black.opacity(0.15), radius: 6, x: 0, y: 2)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    // MARK: - Unified Top Bar (Split View Mode)

    private var splitGlobalToolbar: some View {
        HStack(spacing: 10) {
            Button {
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

            Spacer(minLength: 6)

            // Split View Controls Capsule
            HStack(spacing: 6) {
                Button {
                    swapPanes()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.left.arrow.right")
                        Text("Yer Değiştir")
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
                .disabled(secondaryDocumentID == nil)
                .help("Sol ve sağ panelleri yer değiştir")

                Divider()
                    .frame(height: 16)

                Button {
                    closeSplitView()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "rectangle.split.2x1.fill")
                        Text("Split View Kapat")
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
                .foregroundStyle(Color.accentColor)
                .help("İkinci paneli kapat ve tam ekrana dön")
            }
            .padding(.horizontal, 4)
            .background(
                Capsule()
                    .fill(Color(uiColor: .secondarySystemFill))
            )

            Spacer(minLength: 6)

            // Mini University Portal Browser Toggle
            Button {
                togglePortalBrowser()
            } label: {
                Image(systemName: "graduationcap")
                    .font(.body.weight(.medium))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(isPortalBrowserOpen ? Color.accentColor : nil)
            .help("Mini Tarayıcı (Üniversite Portalı)")

            // Gemini AI Drawer Toggle
            Button {
                toggleGeminiDrawer()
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
            .help("Gemini AI Yan Panelini Aç/Kapat")

            // Global Pencil-Only Toggle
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
            .help("Sadece Apple Pencil ile Çiz modunu aç/kapat")

            // Global Custom Pen Bar Toggle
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
            .help("Kalem Barını Göster/Gizle")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: - Resizable Divider

    private func splitDivider(contentWidth: CGFloat) -> some View {
        let isDragging = dragStartRatio != nil

        return ZStack {
            Rectangle()
                .fill(Color(uiColor: .separator).opacity(isDragging ? 0.55 : 0.3))
                .frame(width: 1)

            Capsule()
                .fill(isDragging ? Color.accentColor : Color.secondary.opacity(0.55))
                .frame(width: 5, height: 48)
                .animation(.easeInOut(duration: 0.12), value: isDragging)
        }
        .frame(width: dividerWidth)
        .frame(maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .named("niraSplitWorkspace"))
                .onChanged { value in
                    if dragStartRatio == nil {
                        dragStartRatio = splitRatio
                    }
                    let base = dragStartRatio ?? splitRatio
                    let delta = value.translation.width / max(contentWidth, 1)
                    splitRatio = min(max(base + delta, minSplitRatio), maxSplitRatio)
                }
                .onEnded { _ in
                    dragStartRatio = nil
                }
        )
        .onTapGesture(count: 2) {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                splitRatio = 0.50
            }
        }
        .accessibilityLabel("Panel genişliği ayırıcısı")
    }

    // MARK: - Pane Router

    @ViewBuilder
    private func paneEditor(for docID: UUID, slot: EditorPaneSlot, isSplitMode: Bool) -> some View {
        if let doc = store.document(for: docID) {
            switch doc.kind {
            case .notebook:
                NotebookEditorView(
                    documentID: doc.id,
                    store: store,
                    aiSettings: aiSettings,
                    paneSlot: slot,
                    isSplitMode: isSplitMode,
                    isGeminiDrawerOpen: isGeminiDrawerOpen,
                    isPortalBrowserOpen: isPortalBrowserOpen,
                    isLocalBridgeRunning: bridgeServer.isRunning,
                    isRegionTranslateActive: regionTranslatePane == slot,
                    scrollMode: appSettings.documentScrollMode,
                    toolPickerManager: toolPickerManager,
                    onClose: onClose,
                    onToggleSplitView: toggleSplitView,
                    onToggleGeminiDrawer: toggleGeminiDrawer,
                    onTogglePortalBrowser: togglePortalBrowser,
                    onOpenLocalBridge: {
                        activeModalSheet = .localBridge
                    },
                    onStartRegionTranslate: {
                        startRegionTranslation(in: slot)
                    },
                    onRegisterPaneContext: { registeredSlot, context in
                        paneContextRegistry.register(context, for: registeredSlot)
                        syncLocalBridgeDocumentStatus()
                        if isGeminiDrawerOpen {
                            DispatchQueue.main.async {
                                drawerContextVersion &+= 1
                            }
                        }
                    },
                    onRegionCaptured: { croppedImage, _ in
                        handleCapturedRegionForLocalTranslation(croppedImage)
                    },
                    onCancelRegionTranslate: {
                        regionTranslatePane = nil
                    },
                    onSwitchDocument: {
                        activeModalSheet = .switchPane(slot)
                    },
                    onClosePane: slot == .secondary ? closeSplitView : nil
                )

            case .pdf:
                PDFEditorView(
                    documentID: doc.id,
                    store: store,
                    aiSettings: aiSettings,
                    paneSlot: slot,
                    isSplitMode: isSplitMode,
                    isGeminiDrawerOpen: isGeminiDrawerOpen,
                    isPortalBrowserOpen: isPortalBrowserOpen,
                    isLocalBridgeRunning: bridgeServer.isRunning,
                    isRegionTranslateActive: regionTranslatePane == slot,
                    scrollMode: appSettings.documentScrollMode,
                    toolPickerManager: toolPickerManager,
                    onClose: onClose,
                    onToggleSplitView: toggleSplitView,
                    onToggleGeminiDrawer: toggleGeminiDrawer,
                    onTogglePortalBrowser: togglePortalBrowser,
                    onOpenLocalBridge: {
                        activeModalSheet = .localBridge
                    },
                    onStartRegionTranslate: {
                        startRegionTranslation(in: slot)
                    },
                    onRegisterPaneContext: { registeredSlot, context in
                        paneContextRegistry.register(context, for: registeredSlot)
                        syncLocalBridgeDocumentStatus()
                        if isGeminiDrawerOpen {
                            DispatchQueue.main.async {
                                drawerContextVersion &+= 1
                            }
                        }
                    },
                    onRegionCaptured: { croppedImage, _ in
                        handleCapturedRegionForLocalTranslation(croppedImage)
                    },
                    onCancelRegionTranslate: {
                        regionTranslatePane = nil
                    },
                    onSwitchDocument: {
                        activeModalSheet = .switchPane(slot)
                    },
                    onClosePane: slot == .secondary ? closeSplitView : nil
                )
            }
        } else {
            ContentUnavailableView(
                "Belge Bulunamadı",
                systemImage: "doc.questionmark",
                description: Text("Seçili belge silinmiş olabilir.")
            )
        }
    }

    // MARK: - Split View, Drawers & Local Translation Actions

    private func toggleSplitView() {
        regionTranslatePane = nil
        toolPickerManager.exitScreenshotMode()
        withAnimation(.easeInOut(duration: 0.2)) {
            isSplitViewActive.toggle()
            if !isSplitViewActive {
                toolPickerManager.activePane = .primary
            }
        }
    }

    private func closeSplitView() {
        regionTranslatePane = nil
        toolPickerManager.exitScreenshotMode()
        withAnimation(.easeInOut(duration: 0.2)) {
            isSplitViewActive = false
            toolPickerManager.activePane = .primary
        }
    }

    private func swapPanes() {
        guard let secondID = secondaryDocumentID else { return }
        regionTranslatePane = nil
        toolPickerManager.exitScreenshotMode()
        let firstID = primaryDocumentID
        withAnimation(.easeInOut(duration: 0.2)) {
            primaryDocumentID = secondID
            secondaryDocumentID = firstID
            toolPickerManager.activePane = (toolPickerManager.activePane == .primary) ? .secondary : .primary
        }
    }

    private func toggleGeminiDrawer() {
        withAnimation(.easeInOut(duration: 0.22)) {
            if !isGeminiDrawerOpen {
                isPortalBrowserOpen = false
            }
            isGeminiDrawerOpen.toggle()
        }
    }

    private func togglePortalBrowser() {
        withAnimation(.easeInOut(duration: 0.22)) {
            if !isPortalBrowserOpen {
                isGeminiDrawerOpen = false
            }
            isPortalBrowserOpen.toggle()
        }
    }

    private func startRegionTranslation(in slot: EditorPaneSlot) {
        toolPickerManager.exitScreenshotMode()
        regionTranslatePane = slot
    }

    private func handleCapturedRegionForLocalTranslation(_ croppedImage: UIImage) {
        regionTranslatePane = nil
        extractionProgressLabel = "Metin okunuyor (Vision OCR)..."
        isExtractingText = true

        Task {
            let recognized = await LocalTextExtractor.recognizeText(in: croppedImage)
            isExtractingText = false

            let trimmed = recognized.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                translationNoticeMessage = "Seçilen bölgede okunabilir metin bulunamadı. Lütfen metni kapsayan biraz daha geniş bir alan seçin."
            } else {
                regionTranslationText = trimmed
                isRegionTranslationPresented = true
            }
        }
    }

    // MARK: - Media Insertion (Photos / Files / VisionKit Scanner)

    private func handleInsertMediaRequest(_ source: MediaInsertSource) {
        switch source {
        case .photos:
            activeModalSheet = .photoLibrary

        case .files:
            showImageFileImporter = true

        case .documentScanner:
            if VNDocumentCameraViewController.isSupported {
                activeModalSheet = .documentScanner
            } else {
                translationNoticeMessage = "Bu cihazda belge tarama kamerası desteklenmiyor."
            }
        }
    }

    private func handleImportedImageFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard !urls.isEmpty else { return }
            Task {
                let loadedImages: [UIImage] = await Task.detached(priority: .userInitiated) {
                    var images: [UIImage] = []
                    for url in urls {
                        let needsAccess = url.startAccessingSecurityScopedResource()
                        defer {
                            if needsAccess {
                                url.stopAccessingSecurityScopedResource()
                            }
                        }
                        if let data = try? Data(contentsOf: url),
                           let img = UIImage(data: data) {
                            images.append(img)
                        }
                    }
                    return images
                }.value

                if loadedImages.isEmpty {
                    translationNoticeMessage = "Seçilen dosyalardan geçerli bir görsel okunamadı."
                } else {
                    toolPickerManager.insertImagesIntoActivePane(loadedImages)
                }
            }

        case .failure(let error):
            translationNoticeMessage = "Görsel seçilemedi: \(error.localizedDescription)"
        }
    }
}
