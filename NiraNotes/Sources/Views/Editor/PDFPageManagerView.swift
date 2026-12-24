import PDFKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PDFPageInsertionRequest: Identifiable, Hashable {
    let id = UUID()
    let insertionIndex: Int
    let referencePageIndex: Int
    let descriptionText: String
}

/// PDF Page Overview & Management Grid Sheet:
/// Displays composite thumbnails (PDF + images + PencilKit ink), supports drag-and-drop page reordering,
/// inserting blank/templated pages before/after any page, duplicating, rotating 90°, and safe deletion.
struct PDFPageManagerView: View {
    let documentID: UUID
    let pdfURL: URL
    let currentPageIndex: Int
    @Bindable var store: LibraryStore
    let onSelectPage: (Int) -> Void
    let onMutationCompleted: (_ scrollToPageIndex: Int?) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var orderedPageIDs: [UUID] = []
    @State private var draggedPageID: UUID?
    @State private var dragOriginIndex: Int?
    @State private var thumbnails: [String: UIImage] = [:]

    @State private var insertionRequest: PDFPageInsertionRequest?
    @State private var pendingDeleteTarget: (index: Int, pageID: UUID)?
    @State private var isMutating: Bool = false
    @State private var busyMessage: String = "PDF güncelleniyor..."
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.adaptive(minimum: 155, maximum: 205), spacing: 18)
    ]

    private var document: NoteDocument? {
        store.document(for: documentID)
    }

    private var revision: Int {
        document?.pdfRevision ?? 0
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "hand.draw")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("Sıralamak için bir sayfaya basılı tutup sürükleyin; işlemler için ··· menüsünü kullanın.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 12)

                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(Array(orderedPageIDs.enumerated()), id: \.element) { index, pageID in
                                pageGridCard(pageID: pageID, index: index)
                                    .opacity(draggedPageID == pageID ? 0.45 : 1.0)
                                    .onDrag {
                                        guard !isMutating else { return NSItemProvider() }
                                        draggedPageID = pageID
                                        dragOriginIndex = index
                                        return NSItemProvider(object: pageID.uuidString as NSString)
                                    }
                                    .onDrop(
                                        of: [UTType.plainText, UTType.text],
                                        delegate: PDFPageGridDropDelegate(
                                            targetPageID: pageID,
                                            orderedPageIDs: $orderedPageIDs,
                                            draggedPageID: $draggedPageID,
                                            dragOriginIndex: $dragOriginIndex,
                                            isMutating: isMutating,
                                            onCommitMove: { fromIndex, toIndex in
                                                commitPageReorder(from: fromIndex, to: toIndex)
                                            }
                                        )
                                    )
                            }

                            addPageEndTile
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 24)
                    }
                }
                .background(Color(uiColor: .systemGroupedBackground))

                if isMutating {
                    ZStack {
                        Color.black.opacity(0.22)
                            .ignoresSafeArea()
                        VStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.large)
                            Text(busyMessage)
                                .font(.subheadline.weight(.semibold))
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 18)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: .black.opacity(0.16), radius: 12, x: 0, y: 5)
                    }
                }
            }
            .navigationTitle("Sayfaları Yönet (\(orderedPageIDs.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") {
                        dismiss()
                    }
                    .disabled(isMutating)
                }

                ToolbarItem(placement: .primaryAction) {
                    Button {
                        openInsertSheet(
                            at: orderedPageIDs.count,
                            referenceIndex: max(orderedPageIDs.count - 1, 0),
                            description: "Belgenin sonuna yeni sayfa eklenecek"
                        )
                    } label: {
                        Label("Sayfa Ekle", systemImage: "plus")
                    }
                    .disabled(isMutating)
                }
            }
            .onAppear {
                syncFromStore()
            }
            .onChange(of: revision) { _, _ in
                syncFromStore()
            }
            .sheet(item: $insertionRequest) { request in
                PDFAddPageSheetView(
                    request: request,
                    onConfirm: { selectedStyle in
                        performInsertTemplatePage(request: request, style: selectedStyle)
                    }
                )
            }
            .alert(
                "Sayfayı Sil",
                isPresented: Binding(
                    get: { pendingDeleteTarget != nil },
                    set: { if !$0 { pendingDeleteTarget = nil } }
                )
            ) {
                Button("Sil", role: .destructive) {
                    if let target = pendingDeleteTarget {
                        pendingDeleteTarget = nil
                        performDeletePage(at: target.index)
                    }
                }
                Button("Vazgeç", role: .cancel) {
                    pendingDeleteTarget = nil
                }
            } message: {
                if let target = pendingDeleteTarget {
                    Text("Sayfa \(target.index + 1) ve üzerindeki tüm çizimler kalıcı olarak silinecek.")
                }
            }
            .alert(
                "İşlem Başarısız",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("Tamam", role: .cancel) {
                    errorMessage = nil
                }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    // MARK: - Page Grid Card

    @ViewBuilder
    private func pageGridCard(pageID: UUID, index: Int) -> some View {
        let isCurrent = index == currentPageIndex
        let cacheKey = thumbnailCacheKey(pageID: pageID, revision: revision)
        let image = thumbnails[cacheKey]

        VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white)
                    .aspectRatio(0.72, contentMode: .fit)
                    .overlay {
                        if let image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .padding(2)
                        } else {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    .shadow(color: .black.opacity(0.10), radius: 6, x: 0, y: 2)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                isCurrent ? Color.accentColor : Color.primary.opacity(0.10),
                                lineWidth: isCurrent ? 3 : 0.75
                            )
                    )

                Text("\(index + 1)")
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundStyle(isCurrent ? Color.white : Color.primary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(isCurrent ? Color.accentColor : Color(uiColor: .secondarySystemBackground).opacity(0.92))
                    )
                    .padding(7)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onTapGesture {
                guard !isMutating else { return }
                onSelectPage(index)
                dismiss()
            }
            .contextMenu {
                pageActionMenuItems(index: index, pageID: pageID)
            }
            .task(id: "\(cacheKey)_\(index)") {
                await loadThumbnailIfNeeded(pageID: pageID, pageIndex: index, cacheKey: cacheKey)
            }

            HStack(spacing: 4) {
                Text("Sayfa \(index + 1)")
                    .font(.caption.weight(isCurrent ? .bold : .medium))
                    .foregroundStyle(isCurrent ? Color.accentColor : .secondary)

                Spacer()

                Menu {
                    pageActionMenuItems(index: index, pageID: pageID)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 24)
                        .contentShape(Rectangle())
                }
                .disabled(isMutating)
            }
            .padding(.horizontal, 4)
        }
    }

    @ViewBuilder
    private func pageActionMenuItems(index: Int, pageID: UUID) -> some View {
        Button {
            openInsertSheet(
                at: index,
                referenceIndex: index,
                description: "Sayfa \(index + 1) öncesine eklenecek"
            )
        } label: {
            Label("Öncesine Sayfa Ekle", systemImage: "arrow.up.to.line")
        }

        Button {
            openInsertSheet(
                at: index + 1,
                referenceIndex: index,
                description: "Sayfa \(index + 1) sonrasına eklenecek"
            )
        } label: {
            Label("Sonrasına Sayfa Ekle", systemImage: "arrow.down.to.line")
        }

        Divider()

        Button {
            performDuplicatePage(at: index)
        } label: {
            Label("Sayfayı Çoğalt", systemImage: "plus.square.on.square")
        }

        Button {
            performRotatePage(at: index, pageID: pageID)
        } label: {
            Label("Döndür (90°)", systemImage: "rotate.right")
        }

        if orderedPageIDs.count > 1 {
            Divider()

            Button(role: .destructive) {
                pendingDeleteTarget = (index: index, pageID: pageID)
            } label: {
                Label("Sil", systemImage: "trash")
            }
        }
    }

    private var addPageEndTile: some View {
        Button {
            openInsertSheet(
                at: orderedPageIDs.count,
                referenceIndex: max(orderedPageIDs.count - 1, 0),
                description: "Belgenin sonuna yeni sayfa eklenecek"
            )
        } label: {
            VStack(spacing: 8) {
                VStack(spacing: 10) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 30))
                    Text("Yeni Sayfa Ekle")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(Color.accentColor)
                .frame(maxWidth: .infinity)
                .aspectRatio(0.72, contentMode: .fit)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            Color.accentColor.opacity(0.45),
                            style: StrokeStyle(lineWidth: 2, dash: [6, 5])
                        )
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.accentColor.opacity(0.06))
                        )
                )

                Text(" ")
                    .font(.caption)
            }
        }
        .buttonStyle(.plain)
        .disabled(isMutating)
    }

    // MARK: - Helpers & Async Mutations

    private func thumbnailCacheKey(pageID: UUID, revision: Int) -> String {
        "\(pageID.uuidString)_\(revision)"
    }

    private func syncFromStore() {
        let ids = store.ensurePDFPageIDs(for: documentID)
        if !ids.isEmpty {
            orderedPageIDs = ids
        }
    }

    private func openInsertSheet(at index: Int, referenceIndex: Int, description: String) {
        insertionRequest = PDFPageInsertionRequest(
            insertionIndex: index,
            referencePageIndex: referenceIndex,
            descriptionText: description
        )
    }

    private func loadThumbnailIfNeeded(pageID: UUID, pageIndex: Int, cacheKey: String) async {
        if thumbnails[cacheKey] != nil { return }
        // Don't load while dragging with mismatched temporary order
        guard draggedPageID == nil else { return }

        let drawingURL = store.pdfAnnotationURL(documentID: documentID, pageID: pageID)
        let imagesMetaURL = store.pdfImagesMetadataURL(documentID: documentID, pageID: pageID)
        let imagesDir = store.imagesDirectoryURL(for: documentID)
        let url = pdfURL

        let rendered: UIImage? = await Task.detached(priority: .utility) {
            PDFPageMutationService.renderCompositePageThumbnail(
                pdfURL: url,
                pageIndex: pageIndex,
                drawingURL: drawingURL,
                imagesMetadataURL: imagesMetaURL,
                imagesDirectoryURL: imagesDir,
                maxDimension: 320
            )
        }.value

        if let rendered {
            thumbnails[cacheKey] = rendered
        }
    }

    private func performInsertTemplatePage(request: PDFPageInsertionRequest, style: PaperTemplateStyle) {
        guard !isMutating else { return }
        isMutating = true
        busyMessage = "Yeni sayfa ekleniyor..."

        Task {
            do {
                let result = try await store.insertTemplatePageInPDF(
                    documentID: documentID,
                    at: request.insertionIndex,
                    referencePageIndex: request.referencePageIndex,
                    style: style
                )
                syncFromStore()
                onMutationCompleted(result.pageIndex)
            } catch {
                errorMessage = error.localizedDescription
            }
            isMutating = false
        }
    }

    private func performDuplicatePage(at index: Int) {
        guard !isMutating else { return }
        isMutating = true
        busyMessage = "Sayfa çoğaltılıyor..."

        Task {
            do {
                let result = try await store.duplicatePDFPage(documentID: documentID, at: index)
                syncFromStore()
                onMutationCompleted(result.pageIndex)
            } catch {
                errorMessage = error.localizedDescription
            }
            isMutating = false
        }
    }

    private func performRotatePage(at index: Int, pageID: UUID) {
        guard !isMutating else { return }
        isMutating = true
        busyMessage = "Sayfa döndürülüyor..."

        Task {
            do {
                try await store.rotatePDFPage(documentID: documentID, at: index)
                // Clear cached thumbnail for rotated page
                thumbnails = thumbnails.filter { !$0.key.hasPrefix(pageID.uuidString) }
                syncFromStore()
                onMutationCompleted(nil)
            } catch {
                errorMessage = error.localizedDescription
            }
            isMutating = false
        }
    }

    private func performDeletePage(at index: Int) {
        guard !isMutating, orderedPageIDs.count > 1 else { return }
        isMutating = true
        busyMessage = "Sayfa siliniyor..."

        Task {
            do {
                try await store.deletePDFPage(documentID: documentID, at: index)
                syncFromStore()
                onMutationCompleted(nil)
            } catch {
                errorMessage = error.localizedDescription
            }
            isMutating = false
        }
    }

    private func commitPageReorder(from sourceIndex: Int, to destinationIndex: Int) {
        guard !isMutating else {
            syncFromStore()
            return
        }
        guard sourceIndex != destinationIndex else { return }

        isMutating = true
        busyMessage = "Sayfa sırası kaydediliyor..."

        Task {
            do {
                try await store.movePDFPage(
                    documentID: documentID,
                    from: sourceIndex,
                    to: destinationIndex
                )
                syncFromStore()
                onMutationCompleted(nil)
            } catch {
                syncFromStore()
                errorMessage = error.localizedDescription
            }
            isMutating = false
        }
    }
}

// MARK: - Smooth Grid Drag-and-Drop Reorder Delegate

@MainActor
private struct PDFPageGridDropDelegate: DropDelegate {
    let targetPageID: UUID
    @Binding var orderedPageIDs: [UUID]
    @Binding var draggedPageID: UUID?
    @Binding var dragOriginIndex: Int?
    let isMutating: Bool
    let onCommitMove: (Int, Int) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        !isMutating && info.hasItemsConforming(to: [UTType.plainText, UTType.text])
    }

    func dropEntered(info: DropInfo) {
        guard !isMutating,
              let dragged = draggedPageID,
              dragged != targetPageID,
              let fromIndex = orderedPageIDs.firstIndex(of: dragged),
              let toIndex = orderedPageIDs.firstIndex(of: targetPageID) else {
            return
        }

        withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
            let moved = orderedPageIDs.remove(at: fromIndex)
            orderedPageIDs.insert(moved, at: toIndex)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        let origin = dragOriginIndex
        let dragged = draggedPageID
        draggedPageID = nil
        dragOriginIndex = nil

        guard let origin,
              let dragged,
              let finalIndex = orderedPageIDs.firstIndex(of: dragged) else {
            return false
        }

        if origin != finalIndex {
            onCommitMove(origin, finalIndex)
        }
        return true
    }
}

// MARK: - Template & Paper Color Sheet for Inserting a New PDF Page

struct PDFAddPageSheetView: View {
    let request: PDFPageInsertionRequest
    let onConfirm: (PaperTemplateStyle) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var style = PaperTemplateStyle(
        paperColor: .white,
        paperTemplate: .lined,
        pageSizePreset: .a4,
        pageOrientation: .portrait,
        templateSpacing: PaperTemplateStyle.defaultSpacing,
        lineOpacity: .medium
    )

    private let templateColumns = [
        GridItem(.adaptive(minimum: 102, maximum: 144), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // Live preview header
                    VStack(spacing: 10) {
                        PaperPreviewView(style: style, cornerRadius: 12)
                            .frame(maxHeight: 190)
                            .animation(.easeInOut(duration: 0.16), value: style.paperColor)
                            .animation(.easeInOut(duration: 0.16), value: style.paperTemplate)

                        VStack(spacing: 4) {
                            Text(request.descriptionText)
                                .font(.subheadline.weight(.semibold))
                            Text("\(style.paperTemplate.displayName) • \(style.paperColor.displayName) • Mevcut PDF sayfa boyutu korunur")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    )

                    // Template picker (Boş, Çizgili, Kareli, Milimetrik, Noktalı, Cornell)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Sayfa Şablonu")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)

                        LazyVGrid(columns: templateColumns, spacing: 10) {
                            ForEach(PaperTemplate.allCases) { template in
                                let isSelected = style.paperTemplate == template
                                Button {
                                    style.paperTemplate = template
                                } label: {
                                    VStack(spacing: 6) {
                                        Image(systemName: template.systemImage)
                                            .font(.title3)
                                            .foregroundStyle(isSelected ? Color.accentColor : .primary)
                                        Text(template.displayName)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(isSelected ? Color.accentColor : .primary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(
                                                isSelected
                                                    ? Color.accentColor.opacity(0.14)
                                                    : Color(uiColor: .tertiarySystemGroupedBackground)
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .strokeBorder(
                                                        isSelected ? Color.accentColor : Color.primary.opacity(0.08),
                                                        lineWidth: isSelected ? 1.8 : 1
                                                    )
                                            )
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    )

                    // Paper color picker
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Kağıt Rengi")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 12) {
                            ForEach(PaperColor.allCases) { color in
                                let isSelected = style.paperColor == color
                                Button {
                                    style.paperColor = color
                                } label: {
                                    VStack(spacing: 6) {
                                        Circle()
                                            .fill(color.swiftUIColor)
                                            .frame(width: 36, height: 36)
                                            .overlay(
                                                Circle()
                                                    .strokeBorder(
                                                        isSelected ? Color.accentColor : Color.primary.opacity(0.22),
                                                        lineWidth: isSelected ? 3 : 1
                                                    )
                                            )
                                        Text(color.displayName)
                                            .font(.caption2.weight(isSelected ? .bold : .medium))
                                            .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(isSelected ? Color.accentColor.opacity(0.10) : Color.clear)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    )

                    // Spacing & opacity when template has lines/grid/dots
                    if style.paperTemplate.supportsSpacingCustomization {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text("Çizgi / Kare Aralığı")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(Int(style.clampedSpacing.rounded())) pt")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }

                            HStack(spacing: 8) {
                                ForEach(TemplateSpacingPreset.allCases) { preset in
                                    let isMatch = abs(style.clampedSpacing - preset.spacingPoints) < 1.5
                                    Button {
                                        style.templateSpacing = preset.spacingPoints
                                    } label: {
                                        Text(preset.displayName)
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .frame(maxWidth: .infinity)
                                            .background(
                                                Capsule()
                                                    .fill(isMatch ? Color.accentColor : Color(uiColor: .tertiarySystemFill))
                                            )
                                            .foregroundStyle(isMatch ? Color.white : .primary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            Slider(
                                value: $style.templateSpacing,
                                in: PaperTemplateStyle.minSpacing...PaperTemplateStyle.maxSpacing,
                                step: 1
                            )

                            VStack(alignment: .leading, spacing: 8) {
                                Text("Çizgi Görünürlüğü")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)

                                Picker("Çizgi Görünürlüğü", selection: $style.lineOpacity) {
                                    ForEach(PaperLineOpacity.allCases) { opacity in
                                        Text(opacity.displayName).tag(opacity)
                                    }
                                }
                                .pickerStyle(.segmented)
                            }
                        }
                        .padding(16)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                        )
                    }
                }
                .padding(20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("PDF'e Yeni Sayfa Ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Sayfayı Ekle") {
                        let chosen = style
                        dismiss()
                        onConfirm(chosen)
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
