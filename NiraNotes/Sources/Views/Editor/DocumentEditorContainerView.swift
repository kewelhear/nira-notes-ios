import SwiftUI

struct DocumentEditorContainerView: View {
    let document: NoteDocument
    @Bindable var store: LibraryStore
    let onClose: () -> Void

    @State private var primaryDocumentID: UUID
    @State private var secondaryDocumentID: UUID?
    @State private var isSplitViewActive: Bool = false
    @State private var splitRatio: CGFloat = 0.50
    @State private var dragStartRatio: CGFloat?
    @State private var switchingPane: EditorPaneSlot?
    @State private var toolPickerManager = WorkspaceToolPickerManager()

    private let minSplitRatio: CGFloat = 0.30
    private let maxSplitRatio: CGFloat = 0.70
    private let dividerWidth: CGFloat = 14

    init(document: NoteDocument, store: LibraryStore, onClose: @escaping () -> Void) {
        self.document = document
        self.store = store
        self.onClose = onClose
        _primaryDocumentID = State(initialValue: document.id)
    }

    var body: some View {
        Group {
            if isSplitViewActive {
                splitWorkspaceView
            } else {
                paneEditor(for: primaryDocumentID, slot: .primary, isSplitMode: false)
                    .id("single-\(primaryDocumentID.uuidString)")
            }
        }
        .sheet(item: $switchingPane) { slot in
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
                        switchingPane = nil
                    },
                    onClose: {
                        switchingPane = nil
                    }
                )
            }
            .presentationDetents([.medium, .large])
        }
        .onDisappear {
            toolPickerManager.hideAll()
        }
    }

    // MARK: - Split Workspace Layout

    private var splitWorkspaceView: some View {
        VStack(spacing: 0) {
            splitGlobalToolbar

            Divider()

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

                    // Subtle live percentage indicator while dragging divider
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
        HStack(spacing: 12) {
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

            Spacer(minLength: 8)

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

            Spacer(minLength: 8)

            // Global Pencil-Only Toggle
            Button {
                store.pencilOnlyMode.toggle()
            } label: {
                HStack(spacing: 5) {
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

            // Global ToolPicker Toggle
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
        }
        .padding(.horizontal, 14)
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
                    paneSlot: slot,
                    isSplitMode: isSplitMode,
                    toolPickerManager: toolPickerManager,
                    onClose: onClose,
                    onToggleSplitView: toggleSplitView,
                    onSwitchDocument: {
                        switchingPane = slot
                    },
                    onClosePane: slot == .secondary ? closeSplitView : nil
                )

            case .pdf:
                PDFEditorView(
                    documentID: doc.id,
                    store: store,
                    paneSlot: slot,
                    isSplitMode: isSplitMode,
                    toolPickerManager: toolPickerManager,
                    onClose: onClose,
                    onToggleSplitView: toggleSplitView,
                    onSwitchDocument: {
                        switchingPane = slot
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

    // MARK: - Split View Actions

    private func toggleSplitView() {
        withAnimation(.easeInOut(duration: 0.2)) {
            isSplitViewActive.toggle()
            if !isSplitViewActive {
                toolPickerManager.activePane = .primary
            }
        }
    }

    private func closeSplitView() {
        withAnimation(.easeInOut(duration: 0.2)) {
            isSplitViewActive = false
            toolPickerManager.activePane = .primary
        }
    }

    private func swapPanes() {
        guard let secondID = secondaryDocumentID else { return }
        let firstID = primaryDocumentID
        withAnimation(.easeInOut(duration: 0.2)) {
            primaryDocumentID = secondID
            secondaryDocumentID = firstID
            toolPickerManager.activePane = (toolPickerManager.activePane == .primary) ? .secondary : .primary
        }
    }
}
