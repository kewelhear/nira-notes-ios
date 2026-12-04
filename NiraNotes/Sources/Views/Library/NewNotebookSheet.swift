import SwiftUI

struct NewNotebookSheet: View {
    let folders: [NoteFolder]
    let initialFolderID: UUID?
    let onCreate: (String, UUID?, PaperColor, PaperTemplate, PageOrientation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String = ""
    @State private var selectedFolderID: UUID?
    @State private var selectedColor: PaperColor = .white
    @State private var selectedTemplate: PaperTemplate = .lined
    @State private var selectedOrientation: PageOrientation = .portrait

    private let templateColumns = [
        GridItem(.adaptive(minimum: 112, maximum: 150), spacing: 12)
    ]

    init(
        folders: [NoteFolder],
        initialFolderID: UUID?,
        initialColor: PaperColor = .white,
        initialTemplate: PaperTemplate = .lined,
        onCreate: @escaping (String, UUID?, PaperColor, PaperTemplate, PageOrientation) -> Void
    ) {
        self.folders = folders
        self.initialFolderID = initialFolderID
        self.onCreate = onCreate
        _selectedFolderID = State(initialValue: initialFolderID)
        _selectedColor = State(initialValue: initialColor)
        _selectedTemplate = State(initialValue: initialTemplate)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    // Live Paper Preview Header
                    VStack(spacing: 12) {
                        PaperPreviewView(
                            paperColor: selectedColor,
                            paperTemplate: selectedTemplate,
                            orientation: selectedOrientation,
                            cornerRadius: 12
                        )
                        .frame(maxHeight: 220)
                        .animation(.easeInOut(duration: 0.2), value: selectedOrientation)
                        .animation(.easeInOut(duration: 0.15), value: selectedColor)

                        Text("\(selectedColor.displayName) • \(selectedTemplate.displayName) • \(selectedOrientation.displayName)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .padding(.horizontal, 16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    )

                    // Notebook Name & Folder
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Defter Adı")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextField("Örn: Fizik Ders Notları", text: $title)
                                .textFieldStyle(.roundedBorder)
                        }

                        if !folders.isEmpty {
                            HStack {
                                Text("Klasör")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Picker("Klasör", selection: $selectedFolderID) {
                                    Text("Klasörsüz").tag(UUID?.none)
                                    ForEach(folders) { folder in
                                        Text(folder.name).tag(Optional(folder.id))
                                    }
                                }
                                .pickerStyle(.menu)
                            }
                        }

                        // Orientation
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Sayfa Yönü")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Picker("Sayfa Yönü", selection: $selectedOrientation) {
                                ForEach(PageOrientation.allCases) { orientation in
                                    Label(orientation.displayName, systemImage: orientation.systemImage)
                                        .tag(orientation)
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

                    // Paper Color
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Kağıt Rengi")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 12) {
                            ForEach(PaperColor.allCases) { color in
                                Button {
                                    selectedColor = color
                                } label: {
                                    VStack(spacing: 8) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(color.swiftUIColor)
                                                .frame(height: 50)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .strokeBorder(
                                                            selectedColor == color
                                                                ? Color.accentColor
                                                                : color.borderSwiftUIColor,
                                                            lineWidth: selectedColor == color ? 2.5 : 1
                                                        )
                                                )

                                            if selectedColor == color {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.title3)
                                                    .foregroundStyle(Color.accentColor)
                                                    .background(Circle().fill(.white).padding(3))
                                            }
                                        }

                                        Text(color.displayName)
                                            .font(.caption.weight(selectedColor == color ? .bold : .medium))
                                            .foregroundStyle(selectedColor == color ? Color.accentColor : .primary)
                                    }
                                }
                                .buttonStyle(.plain)
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    )

                    // Paper Template
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Kağıt Şablonu")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)

                        LazyVGrid(columns: templateColumns, spacing: 12) {
                            ForEach(PaperTemplate.allCases) { template in
                                Button {
                                    selectedTemplate = template
                                } label: {
                                    VStack(spacing: 8) {
                                        PaperPreviewView(
                                            paperColor: selectedColor,
                                            paperTemplate: template,
                                            orientation: .portrait,
                                            cornerRadius: 8
                                        )
                                        .frame(height: 96)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(
                                                    selectedTemplate == template ? Color.accentColor : Color.clear,
                                                    lineWidth: 2.5
                                                )
                                        )

                                        Text(template.displayName)
                                            .font(.caption.weight(selectedTemplate == template ? .bold : .medium))
                                            .foregroundStyle(selectedTemplate == template ? Color.accentColor : .primary)
                                    }
                                    .padding(8)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(
                                                selectedTemplate == template
                                                    ? Color.accentColor.opacity(0.10)
                                                    : Color(uiColor: .tertiarySystemGroupedBackground)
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
                }
                .padding(20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Yeni Defter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Oluştur") {
                        onCreate(
                            title,
                            selectedFolderID,
                            selectedColor,
                            selectedTemplate,
                            selectedOrientation
                        )
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
