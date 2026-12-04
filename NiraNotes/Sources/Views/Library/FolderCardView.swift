import SwiftUI

struct FolderCardView: View {
    let folder: NoteFolder
    let itemCount: Int
    let isDropTargeted: Bool
    let onOpen: () -> Void
    let onRename: () -> Void
    let onChangeColor: (FolderColor) -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                folder.color.swiftUIColor.opacity(isDropTargeted ? 0.30 : 0.16),
                                folder.color.swiftUIColor.opacity(isDropTargeted ? 0.16 : 0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(height: 196)
                    .frame(maxWidth: .infinity)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                isDropTargeted
                                    ? folder.color.swiftUIColor
                                    : folder.color.swiftUIColor.opacity(0.24),
                                lineWidth: isDropTargeted ? 2.5 : 1
                            )
                    )

                VStack(spacing: 10) {
                    Image(systemName: isDropTargeted ? "folder.fill.badge.plus" : "folder.fill")
                        .font(.system(size: 62))
                        .foregroundStyle(folder.color.swiftUIColor)
                        .shadow(color: folder.color.swiftUIColor.opacity(0.25), radius: 8, x: 0, y: 4)
                        .scaleEffect(isDropTargeted ? 1.12 : 1.0)

                    if isDropTargeted {
                        Text("Klasöre Bırak")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(folder.color.swiftUIColor))
                            .foregroundStyle(Color.white)
                    }
                }
                .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isDropTargeted)

                VStack {
                    Spacer()
                    HStack {
                        HStack(spacing: 4) {
                            Image(systemName: "folder")
                                .font(.caption2.weight(.semibold))
                            Text("Klasör")
                                .font(.caption2.weight(.semibold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                        .foregroundStyle(Color.primary)
                        Spacer()
                    }
                    .padding(8)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(folder.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)

                Text(itemCount == 0 ? "Boş klasör" : "\(itemCount) belge")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    isDropTargeted
                        ? folder.color.swiftUIColor.opacity(0.10)
                        : Color(uiColor: .secondarySystemGroupedBackground)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? folder.color.swiftUIColor : Color.primary.opacity(0.06),
                    lineWidth: isDropTargeted ? 2.5 : 1
                )
        )
        .shadow(color: .black.opacity(isDropTargeted ? 0.12 : 0.04), radius: isDropTargeted ? 10 : 6, x: 0, y: 2)
        .scaleEffect(isDropTargeted ? 1.03 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.75), value: isDropTargeted)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture {
            onOpen()
        }
        .contextMenu {
            Button {
                onOpen()
            } label: {
                Label("Klasörü Aç", systemImage: "folder")
            }

            Button {
                onRename()
            } label: {
                Label("Yeniden Adlandır", systemImage: "pencil")
            }

            Menu {
                ForEach(FolderColor.allCases) { color in
                    Button {
                        onChangeColor(color)
                    } label: {
                        Label(
                            color.displayName,
                            systemImage: folder.color == color ? "checkmark.circle.fill" : "circle.fill"
                        )
                    }
                }
            } label: {
                Label("Renk Değiştir", systemImage: "paintpalette")
            }

            Divider()

            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("Klasörü Sil", systemImage: "trash")
            }
        }
    }
}
