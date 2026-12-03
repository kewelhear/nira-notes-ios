import SwiftUI

struct PDFEditorView: View {
    let documentID: UUID
    @Bindable var store: LibraryStore
    let onClose: () -> Void

    @State private var isToolPickerVisible: Bool = true
    @State private var showClearConfirmation: Bool = false
    @State private var showRenameAlert: Bool = false
    @State private var showGoToPageAlert: Bool = false
    @State private var renameText: String = ""
    @State private var pageJumpText: String = ""
    @State private var controller = PDFEditorController()

    private var document: NoteDocument? {
        store.document(for: documentID)
    }

    var body: some View {
        Group {
            if let doc = document, let pdfURL = store.pdfURL(for: doc) {
                VStack(spacing: 0) {
                    topToolbar(doc: doc)

                    Divider()

                    PDFAnnotationCanvasView(
                        documentID: doc.id,
                        pdfURL: pdfURL,
                        initialPageIndex: doc.lastViewedPageIndex,
                        pencilOnlyMode: store.pencilOnlyMode,
                        isToolPickerVisible: isToolPickerVisible,
                        store: store,
                        controller: controller
                    )
                    .ignoresSafeArea(.container, edges: .bottom)
                }
                .background(Color(uiColor: .systemGroupedBackground))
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

    @ViewBuilder
    private func topToolbar(doc: NoteDocument) -> some View {
        HStack(spacing: 12) {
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

            Spacer(minLength: 8)

            // PDF page controls
            HStack(spacing: 4) {
                Button {
                    controller.previousPage()
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 28, height: 28)
                }
                .disabled(controller.currentPageIndex <= 0)

                Button {
                    pageJumpText = "\(controller.currentPageIndex + 1)"
                    showGoToPageAlert = true
                } label: {
                    Text("\(controller.currentPageIndex + 1) / \(controller.pageCount)")
                        .font(.subheadline.monospacedDigit().weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }

                Button {
                    controller.nextPage()
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 28, height: 28)
                }
                .disabled(controller.currentPageIndex >= controller.pageCount - 1)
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
                    controller.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .frame(width: 32, height: 32)
                }
                .disabled(!controller.canUndo)
                .help("Geri Al")

                Button {
                    controller.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .frame(width: 32, height: 32)
                }
                .disabled(!controller.canRedo)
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
                    .font(.title3)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }
}
