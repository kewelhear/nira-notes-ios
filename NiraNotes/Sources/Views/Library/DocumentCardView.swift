import PencilKit
import SwiftUI

struct DocumentCardView: View {
    let document: NoteDocument
    let folder: NoteFolder?
    let store: LibraryStore
    let onOpen: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    @State private var liveThumbnail: UIImage?

    private static let dateFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "tr_TR")
        formatter.unitsStyle = .short
        return formatter
    }()

    private var thumbnailTaskID: String {
        "\(document.id.uuidString)-\(document.thumbnailVersion)"
    }

    private var firstPagePaperStyle: PaperTemplateStyle {
        if let firstPage = document.pages.first {
            return document.effectiveStyle(for: firstPage)
        }
        return document.defaultPaperStyle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                previewContent
                    .frame(height: 196)
                    .frame(maxWidth: .infinity)
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    )

                // Favorite button overlay
                Button {
                    store.toggleFavorite(document.id)
                } label: {
                    Image(systemName: document.isFavorite ? "star.fill" : "star")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(document.isFavorite ? .yellow : .secondary)
                        .padding(7)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .padding(8)

                // Kind badge bottom-left
                VStack {
                    Spacer()
                    HStack {
                        kindBadge
                        Spacer()
                    }
                    .padding(8)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(document.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text("\(document.pageCount) sayfa")
                    Text("•")
                    Text(Self.dateFormatter.localizedString(for: document.updatedAt, relativeTo: Date()))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                if let folder {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(folder.color.swiftUIColor)
                            .frame(width: 7, height: 7)
                        Text(folder.name)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.top, 1)
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture {
            onOpen()
        }
        .contextMenu {
            Button {
                onOpen()
            } label: {
                Label("Aç", systemImage: "arrow.up.right.square")
            }

            Button {
                store.toggleFavorite(document.id)
            } label: {
                Label(
                    document.isFavorite ? "Favorilerden Çıkar" : "Favorilere Ekle",
                    systemImage: document.isFavorite ? "star.slash" : "star"
                )
            }

            Button {
                onRename()
            } label: {
                Label("Yeniden Adlandır", systemImage: "pencil")
            }

            if document.folderID != nil {
                Button {
                    store.moveDocument(document.id, toFolder: nil)
                } label: {
                    Label("Ana Dizine Taşı", systemImage: "arrow.uturn.left.circle")
                }
            }

            Menu {
                Button {
                    store.moveDocument(document.id, toFolder: nil)
                } label: {
                    Label("Ana Dizin (Klasörsüz)", systemImage: document.folderID == nil ? "checkmark" : "tray")
                }

                if !store.folders.isEmpty {
                    Divider()
                    ForEach(store.folders) { targetFolder in
                        Button {
                            store.moveDocument(document.id, toFolder: targetFolder.id)
                        } label: {
                            Label(
                                targetFolder.name,
                                systemImage: document.folderID == targetFolder.id ? "checkmark" : "folder"
                            )
                        }
                    }
                }
            } label: {
                Label("Klasöre Taşı", systemImage: "folder")
            }

            Divider()

            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("Sil", systemImage: "trash")
            }
        }
        .task(id: thumbnailTaskID) {
            let loaded = await ThumbnailGenerator.shared.loadOrGenerateThumbnail(
                for: document,
                store: store
            )
            if !Task.isCancelled {
                liveThumbnail = loaded
            }
        }
    }

    @ViewBuilder
    private var previewContent: some View {
        let displayImage = liveThumbnail ?? ThumbnailGenerator.shared.cachedThumbnail(for: document.id)

        ZStack {
            Color(uiColor: .tertiarySystemGroupedBackground)

            if let image = displayImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.75)
                    )
                    .shadow(color: .black.opacity(0.11), radius: 4, x: 0, y: 2)
                    .padding(10)
            } else {
                switch document.kind {
                case .notebook:
                    PaperPreviewView(
                        style: firstPagePaperStyle,
                        cornerRadius: 8
                    )
                    .padding(14)

                case .pdf:
                    VStack(spacing: 8) {
                        Image(systemName: "doc.richtext.fill")
                            .font(.system(size: 38))
                            .foregroundStyle(.red.opacity(0.8))
                        Text("PDF")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var kindBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: document.kind == .pdf ? "doc.richtext" : document.paperTemplate.systemImage)
                .font(.caption2.weight(.semibold))
            Text(document.kind == .pdf ? "PDF" : document.paperTemplate.displayName)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
        .foregroundStyle(.primary)
    }
}
