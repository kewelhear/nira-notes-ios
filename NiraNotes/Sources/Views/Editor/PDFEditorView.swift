import SwiftUI
import UIKit

struct PDFEditorView: View {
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

    @State private var showClearConfirmation: Bool = false
    @State private var showRenameAlert: Bool = false
    @State private var showGoToPageAlert: Bool = false
    @State private var renameText: String = ""
    @State private var pageJumpText: String = ""
    @State private var controller = PDFEditorController()

    @State private var isExportingPDF: Bool = false
    @State private var exportedPDFItem: ExportedPDFItem?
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

                        ZStack {
                            PDFAnnotationCanvasView(
                                documentID: doc.id,
                                pdfURL: pdfURL,
                                initialPageIndex: doc.lastViewedPageIndex,
                                pencilOnlyMode: store.pencilOnlyMode,
                                paneSlot: paneSlot,
                                toolPickerManager: toolPickerManager,
                                store: store,
                                controller: controller
                            )
                            .ignoresSafeArea(.container, edges: .bottom)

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
                .sheet(item: $exportedPDFItem) { item in
                    ActivityShareSheet(items: [item.url])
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
                .onAppear {
                    publishPaneContext(for: doc)
                }
                .onChange(of: controller.currentPageIndex) { _, _ in
                    publishPaneContext(for: doc)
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
        }
    }

    // MARK: - Full Single-Pane Toolbar

    @ViewBuilder
    private func fullTopToolbar(doc: NoteDocument) -> some View {
        HStack(spacing: 8) {
            Button {
                controller.saveAll()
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
                        .foregroundStyle(.red)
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

            // Translate Menu
            Menu {
                Button {
                    controller.saveAll()
                    onStartRegionTranslate()
                } label: {
                    Label("Bölge Seçerek Çevir", systemImage: "crop")
                }

                Button {
                    controller.saveAll()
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
                            .foregroundStyle(.red)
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

                pageControlsPill(compact: true)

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
                controller.requestFocus()
            }
        }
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
                controller.toggleDisplayMode()
            } label: {
                Label(
                    controller.isContinuousScroll ? "Tek Sayfa Görünümü" : "Sürekli Kaydırma",
                    systemImage: controller.isContinuousScroll ? "doc" : "doc.on.doc"
                )
            }

            Button {
                controller.resetZoom()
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

            Divider()

            Button(role: .destructive) {
                showClearConfirmation = true
            } label: {
                Label("Bu Sayfadaki Çizimleri Temizle", systemImage: "eraser")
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
