import SwiftUI

struct NewNotebookSheet: View {
    let folders: [NoteFolder]
    let initialFolderID: UUID?
    let onCreate: (String, UUID?, PaperTemplateStyle) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String = ""
    @State private var selectedFolderID: UUID?
    @State private var style: PaperTemplateStyle

    init(
        folders: [NoteFolder],
        initialFolderID: UUID?,
        initialColor: PaperColor = .white,
        initialTemplate: PaperTemplate = .lined,
        initialSizePreset: PageSizePreset = .a4,
        initialOrientation: PageOrientation = .portrait,
        onCreate: @escaping (String, UUID?, PaperTemplateStyle) -> Void
    ) {
        self.folders = folders
        self.initialFolderID = initialFolderID
        self.onCreate = onCreate
        _selectedFolderID = State(initialValue: initialFolderID)
        _style = State(
            initialValue: PaperTemplateStyle(
                paperColor: initialColor,
                paperTemplate: initialTemplate,
                pageSizePreset: initialSizePreset,
                pageOrientation: initialOrientation
            )
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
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
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    )

                    // Full Live-Preview Page Size, Orientation, Template, Spacing, Opacity & Color Picker
                    PaperStyleEditorSection(style: $style)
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
                        onCreate(title, selectedFolderID, style)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
