import SwiftUI

enum AgendaTheme {
    /// Signature Nira Notes deep navy (light) / soft slate-blue (dark) accent for Agenda highlights.
    static let navy = Color(red: 0.12, green: 0.22, blue: 0.44)
    static let ivoryTint = Color(red: 0.985, green: 0.972, blue: 0.935)
}

/// Reusable interactive task row with checkbox, strikethrough completion, optional time badge, edit, and delete.
struct AgendaTaskRowView: View {
    let task: AgendaTaskItem
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onToggle) {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .font(.subheadline.weight(task.isCompleted ? .regular : .medium))
                    .strikethrough(task.isCompleted, color: .secondary)
                    .foregroundStyle(task.isCompleted ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)

                if let time = task.timeLabel, !time.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.caption2)
                        Text(time)
                            .font(.caption2.monospacedDigit().weight(.semibold))
                    }
                    .foregroundStyle(task.isCompleted ? Color.secondary : Color.accentColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(
                                task.isCompleted
                                    ? Color(uiColor: .tertiarySystemFill)
                                    : Color.accentColor.opacity(0.12)
                            )
                    )
                }
            }

            Spacer(minLength: 8)

            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color(uiColor: .tertiarySystemFill)))
            }
            .buttonStyle(.plain)
            .help("Görevi Düzenle")

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.red.opacity(0.85))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.red.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .help("Görevi Sil")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(uiColor: .tertiarySystemGroupedBackground))
        )
    }
}

/// Inline keyboard bar for rapidly adding a task or meeting action item with an optional time tag.
struct AgendaQuickTaskAddBar: View {
    let placeholder: String
    let onAdd: (_ title: String, _ timeLabel: String?) -> Void

    @State private var text: String = ""
    @State private var includeTime: Bool = false
    @State private var selectedTime: Date = AgendaDateHelper.timeDate(from: nil)

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .submitLabel(.done)
                    .onSubmit(submit)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                    )

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        includeTime.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: includeTime ? "clock.fill" : "clock")
                        if includeTime {
                            Text(AgendaDateHelper.timeString(for: selectedTime))
                                .font(.caption.monospacedDigit().weight(.semibold))
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(includeTime ? Color.accentColor.opacity(0.15) : Color(uiColor: .tertiarySystemFill))
                    )
                    .foregroundStyle(includeTime ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .help("Saat Etiketi Ekle")

                Button(action: submit) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(
                            text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? Color.secondary.opacity(0.45)
                                : Color.accentColor
                        )
                }
                .buttonStyle(.plain)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if includeTime {
                HStack(spacing: 10) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                    Text("Saat Etiketi:")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    DatePicker(
                        "",
                        selection: $selectedTime,
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    Spacer()
                    Button("Kaldır") {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            includeTime = false
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.accentColor.opacity(0.08))
                )
            }
        }
    }

    private func submit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let timeStr = includeTime ? AgendaDateHelper.timeString(for: selectedTime) : nil
        onAdd(trimmed, timeStr)
        text = ""
        includeTime = false
    }
}

/// Compact sheet for editing an existing task's title and optional time label.
struct AgendaEditTaskSheet: View {
    let task: AgendaTaskItem
    let onSave: (_ title: String, _ timeLabel: String?) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var title: String = ""
    @State private var includeTime: Bool = false
    @State private var selectedTime: Date = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section("Görev") {
                    TextField("Görev metni", text: $title)
                }

                Section("Saat Etiketi (İsteğe Bağlı)") {
                    Toggle("Saat Belirle", isOn: $includeTime)
                    if includeTime {
                        DatePicker(
                            "Saat",
                            selection: $selectedTime,
                            displayedComponents: .hourAndMinute
                        )
                    }
                }
            }
            .navigationTitle("Görevi Düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        let timeStr = includeTime ? AgendaDateHelper.timeString(for: selectedTime) : nil
                        onSave(title, timeStr)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                title = task.title
                includeTime = (task.timeLabel != nil && !(task.timeLabel?.isEmpty ?? true))
                selectedTime = AgendaDateHelper.timeDate(from: task.timeLabel)
            }
        }
        .presentationDetents([.medium])
    }
}
