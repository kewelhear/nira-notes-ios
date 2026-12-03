import SwiftUI

struct NewFolderSheet: View {
    let onCreate: (String, FolderColor) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var folderName: String = ""
    @State private var selectedColor: FolderColor = .indigo
    @FocusState private var isNameFocused: Bool

    private let colorColumns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 5)

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 10) {
                            ZStack {
                                Circle()
                                    .fill(selectedColor.swiftUIColor.opacity(0.16))
                                    .frame(width: 78, height: 78)
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 38))
                                    .foregroundStyle(selectedColor.swiftUIColor)
                            }
                            Text(folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                 ? "Yeni Klasör"
                                 : folderName)
                                .font(.headline)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 8)
                }
                .listRowBackground(Color.clear)

                Section("Klasör Adı") {
                    TextField("Örn: Matematik, Ders Notları", text: $folderName)
                        .focused($isNameFocused)
                        .submitLabel(.done)
                        .onSubmit {
                            submit()
                        }
                }

                Section("Klasör Rengi") {
                    LazyVGrid(columns: colorColumns, spacing: 14) {
                        ForEach(FolderColor.allCases) { color in
                            Button {
                                selectedColor = color
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(color.swiftUIColor)
                                        .frame(width: 38, height: 38)
                                    if selectedColor == color {
                                        Circle()
                                            .strokeBorder(.white, lineWidth: 3)
                                            .frame(width: 30, height: 30)
                                        Image(systemName: "checkmark")
                                            .font(.caption.bold())
                                            .foregroundStyle(.white)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(color.displayName)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .navigationTitle("Yeni Klasör")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Oluştur") {
                        submit()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                isNameFocused = true
            }
        }
    }

    private func submit() {
        onCreate(folderName, selectedColor)
        dismiss()
    }
}
