import SwiftUI

/// Monday–Sunday weekly calendar grid with inline task completion, direct "+ Görev Ekle" on each day card,
/// meeting badges, week navigation arrows, and "Bugün" jump button.
struct WeeklyCalendarView: View {
    @Bindable var agendaStore: AgendaStore
    @Binding var selectedWeekStart: Date
    let onOpenDay: (String) -> Void
    let onOpenMeeting: (AgendaMeetingNote) -> Void
    let onCreateMeetingOnDate: (Date) -> Void

    @State private var quickAddDateKey: String?
    @State private var quickAddText: String = ""
    @State private var quickAddIncludeTime: Bool = false
    @State private var quickAddTime: Date = AgendaDateHelper.timeDate(from: nil)
    @State private var taskBeingEdited: (dateKey: String, task: AgendaTaskItem)?

    private let columns = [
        GridItem(.adaptive(minimum: 255, maximum: 400), spacing: 14)
    ]

    private var weekDates: [Date] {
        AgendaDateHelper.weekDates(startingFrom: selectedWeekStart)
    }

    private var isViewingCurrentWeek: Bool {
        let currentMonday = AgendaDateHelper.startOfWeek(containing: Date())
        return AgendaDateHelper.dateKey(for: currentMonday) == AgendaDateHelper.dateKey(for: selectedWeekStart)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                weekNavigationHeader

                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    ForEach(weekDates, id: \.self) { date in
                        let key = AgendaDateHelper.dateKey(for: date)
                        dayCard(date: date, dateKey: key)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .sheet(isPresented: Binding(
            get: { taskBeingEdited != nil },
            set: { if !$0 { taskBeingEdited = nil } }
        )) {
            if let editing = taskBeingEdited {
                AgendaEditTaskSheet(task: editing.task) { newTitle, newTime in
                    agendaStore.updateTask(
                        id: editing.task.id,
                        in: editing.dateKey,
                        title: newTitle,
                        timeLabel: newTime
                    )
                }
            }
        }
    }

    // MARK: - Week Navigation Header

    private var weekNavigationHeader: some View {
        let stats = agendaStore.weekStats(startingFrom: selectedWeekStart)

        return HStack(spacing: 12) {
            HStack(spacing: 4) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        selectedWeekStart = AgendaDateHelper.addingDays(-7, to: selectedWeekStart)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Önceki Hafta")

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        selectedWeekStart = AgendaDateHelper.startOfWeek(containing: Date())
                    }
                } label: {
                    Text("Bugün")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(isViewingCurrentWeek ? Color.accentColor : nil)

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        selectedWeekStart = AgendaDateHelper.addingDays(7, to: selectedWeekStart)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Sonraki Hafta")
            }

            Text(AgendaDateHelper.weekRangeTitle(startingFrom: selectedWeekStart))
                .font(.title3.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                if stats.totalTasks > 0 {
                    Label("\(stats.completedTasks)/\(stats.totalTasks) Görev", systemImage: "checkmark.circle")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                }

                if stats.meetingCount > 0 {
                    Label("\(stats.meetingCount) Toplantı", systemImage: "person.2.fill")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Color.indigo)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.indigo.opacity(0.12)))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Single Day Card

    @ViewBuilder
    private func dayCard(date: Date, dateKey: String) -> some View {
        let isToday = AgendaDateHelper.isToday(date)
        let record = agendaStore.record(for: dateKey)
        let tasks = record.tasks
        let meetings = record.meetings.sorted { $0.meetingDate < $1.meetingDate }
        let hasDrawing = agendaStore.hasDayDrawing(for: dateKey)
        let hasDailyText = !record.dailyNoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isQuickAdding = (quickAddDateKey == dateKey)

        VStack(alignment: .leading, spacing: 12) {
            // Card Header (tapping opens full hybrid Day Detail)
            Button {
                onOpenDay(dateKey)
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    Text(AgendaDateHelper.dayNumberString(for: date))
                        .font(.title3.monospacedDigit().weight(.bold))
                        .foregroundStyle(isToday ? Color.white : Color.primary)
                        .frame(width: 36, height: 36)
                        .background(
                            Circle()
                                .fill(isToday ? Color.accentColor : Color(uiColor: .tertiarySystemFill))
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(AgendaDateHelper.weekdayName(for: date))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(isToday ? Color.accentColor : Color.primary)

                            if isToday {
                                Text("Bugün")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.accentColor))
                            }
                        }

                        Text(AgendaDateHelper.shortDateLabel(for: date))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 5) {
                        if hasDrawing {
                            Image(systemName: "pencil.tip.crop.circle.fill")
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                                .help("El yazısı çizimi var")
                        }
                        if hasDailyText {
                            Image(systemName: "doc.text.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .help("Günlük metin notu var")
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()

            // Meetings scheduled on this day
            if !meetings.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(meetings) { meeting in
                        Button {
                            onOpenMeeting(meeting)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "person.2.fill")
                                    .font(.caption2)
                                    .foregroundStyle(Color.indigo)
                                Text(AgendaDateHelper.timeString(for: meeting.meetingDate))
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .foregroundStyle(Color.indigo)
                                Text(meeting.displayTitle)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                if agendaStore.hasMeetingDrawing(for: meeting.id) {
                                    Image(systemName: "pencil.tip")
                                        .font(.caption2)
                                        .foregroundStyle(Color.indigo.opacity(0.8))
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.indigo.opacity(0.10))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Daily tasks list
            if tasks.isEmpty && meetings.isEmpty && !isQuickAdding {
                Button {
                    onOpenDay(dateKey)
                } label: {
                    Text("Planlanmış görev yok")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            } else if !tasks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(tasks) { task in
                        HStack(alignment: .top, spacing: 8) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    agendaStore.toggleTask(id: task.id, in: dateKey)
                                }
                            } label: {
                                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary)
                                    .padding(.top, 1)
                            }
                            .buttonStyle(.plain)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(task.title)
                                    .font(.caption.weight(task.isCompleted ? .regular : .medium))
                                    .strikethrough(task.isCompleted, color: .secondary)
                                    .foregroundStyle(task.isCompleted ? .secondary : .primary)
                                    .lineLimit(2)

                                if let time = task.timeLabel, !time.isEmpty {
                                    Text(time)
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(task.isCompleted ? Color.secondary : Color.accentColor)
                                }
                            }

                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button {
                                taskBeingEdited = (dateKey, task)
                            } label: {
                                Label("Düzenle", systemImage: "pencil")
                            }

                            Button {
                                agendaStore.toggleTask(id: task.id, in: dateKey)
                            } label: {
                                Label(
                                    task.isCompleted ? "Tamamlanmadı İşaretle" : "Tamamlandı İşaretle",
                                    systemImage: task.isCompleted ? "circle" : "checkmark.circle"
                                )
                            }

                            Divider()

                            Button(role: .destructive) {
                                agendaStore.deleteTask(id: task.id, in: dateKey)
                            } label: {
                                Label("Sil", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            // Inline Quick Task Add inside card
            if isQuickAdding {
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        TextField("Yeni görev...", text: $quickAddText)
                            .textFieldStyle(.plain)
                            .font(.caption)
                            .submitLabel(.done)
                            .onSubmit {
                                commitQuickAdd(for: dateKey)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                            )

                        Button {
                            quickAddIncludeTime.toggle()
                        } label: {
                            Image(systemName: quickAddIncludeTime ? "clock.fill" : "clock")
                                .font(.caption)
                                .foregroundStyle(quickAddIncludeTime ? Color.accentColor : Color.secondary)
                                .frame(width: 28, height: 28)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(quickAddIncludeTime ? Color.accentColor.opacity(0.14) : Color(uiColor: .tertiarySystemFill))
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    if quickAddIncludeTime {
                        DatePicker("", selection: $quickAddTime, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .datePickerStyle(.compact)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    HStack {
                        Button("Vazgeç") {
                            resetQuickAdd()
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                        Spacer()

                        Button("Ekle") {
                            commitQuickAdd(for: dateKey)
                        }
                        .font(.caption.weight(.bold))
                        .disabled(quickAddText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.accentColor.opacity(0.06))
                )
            } else {
                HStack(spacing: 8) {
                    Button {
                        quickAddText = ""
                        quickAddIncludeTime = false
                        quickAddTime = AgendaDateHelper.timeDate(from: nil, on: date)
                        withAnimation(.easeInOut(duration: 0.16)) {
                            quickAddDateKey = dateKey
                        }
                    } label: {
                        Label("Görev Ekle", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(Color.accentColor.opacity(0.11))
                            )
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        onCreateMeetingOnDate(date)
                    } label: {
                        Image(systemName: "person.badge.plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.indigo)
                            .frame(width: 28, height: 28)
                            .background(
                                Circle()
                                    .fill(Color.indigo.opacity(0.11))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Bu Güne Toplantı Ekle")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 205, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            isToday ? Color.accentColor : Color.primary.opacity(0.07),
                            lineWidth: isToday ? 2.0 : 0.75
                        )
                )
        )
        .shadow(color: Color.black.opacity(isToday ? 0.08 : 0.03), radius: isToday ? 10 : 4, x: 0, y: 2)
    }

    private func commitQuickAdd(for dateKey: String) {
        let trimmed = quickAddText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let timeStr = quickAddIncludeTime ? AgendaDateHelper.timeString(for: quickAddTime) : nil
        agendaStore.addTask(to: dateKey, title: trimmed, timeLabel: timeStr)
        resetQuickAdd()
    }

    private func resetQuickAdd() {
        withAnimation(.easeInOut(duration: 0.14)) {
            quickAddDateKey = nil
            quickAddText = ""
            quickAddIncludeTime = false
        }
    }
}
