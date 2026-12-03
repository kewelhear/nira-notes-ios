import PencilKit
import SwiftUI

struct PageNavigatorSheet: View {
    let document: NoteDocument
    @Binding var currentPageIndex: Int
    let store: LibraryStore
    let onAddPage: () -> Void
    let onDeletePage: (NotebookPage) -> Void

    @Environment(\.dismiss) private var dismiss

    private let columns = [
        GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 18)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(Array(document.pages.enumerated()), id: \.element.id) { index, page in
                        pageTile(page: page, index: index)
                    }

                    Button {
                        onAddPage()
                    } label: {
                        VStack(spacing: 10) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 30))
                            Text("Yeni Sayfa")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(Color.accentColor)
                        .frame(maxWidth: .infinity)
                        .aspectRatio(document.pageOrientation.aspectRatio, contentMode: .fit)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    Color.accentColor.opacity(0.45),
                                    style: StrokeStyle(lineWidth: 2, dash: [6, 5])
                                )
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Color.accentColor.opacity(0.06))
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Sayfalar (\(document.pages.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        onAddPage()
                    } label: {
                        Label("Sayfa Ekle", systemImage: "plus")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func pageTile(page: NotebookPage, index: Int) -> some View {
        let isSelected = index == currentPageIndex
        let drawing = store.loadNotebookDrawing(documentID: document.id, pageID: page.id)

        VStack(spacing: 8) {
            ZStack {
                PaperPreviewView(
                    paperColor: document.paperColor,
                    paperTemplate: document.paperTemplate,
                    orientation: document.pageOrientation,
                    cornerRadius: 10
                )

                if !drawing.strokes.isEmpty {
                    Image(uiImage: drawing.image(
                        from: CGRect(origin: .zero, size: document.pageOrientation.pageSize),
                        scale: 0.4
                    ))
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor : Color.clear,
                        lineWidth: 3
                    )
            )
            .onTapGesture {
                currentPageIndex = index
                dismiss()
            }
            .contextMenu {
                if document.pages.count > 1 {
                    Button(role: .destructive) {
                        onDeletePage(page)
                    } label: {
                        Label("Sayfayı Sil", systemImage: "trash")
                    }
                }
            }

            HStack {
                Text("Sayfa \(index + 1)")
                    .font(.caption.weight(isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)

                Spacer()

                if document.pages.count > 1 {
                    Button(role: .destructive) {
                        onDeletePage(page)
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)
        }
    }
}
