import SwiftUI

/// Hybrid Day Detail workspace combining keyboard tasks/notes and an Apple Pencil `PKCanvasView`
/// using the app's persistent `ToolPreferencesStore` and `CustomDrawingToolbarView`.
struct AgendaDayDetailView: View {
    @State var dateKey: String
    @Bindable var agendaStore: AgendaStore
    @Bindable var appSettings: AppSettingsStore
    let onOpenMeeting: (AgendaMeetingNote) -> Void
    let onCreateMeetingOnDate: (Date) -> Void

    @State private var workspaceMode: AgendaWorkspaceMode = .hybrid
    @State private var pencilOnlyCanvas: Bool = true
    @State private var toolPickerManager = WorkspaceToolPickerManager()
    @State private var drawingController = AgendaDrawingController()

    @State private var dailyNoteDraft: String = ""
    @State private var taskBeingEdited: AgendaTaskItem?
    @State private var showClearDrawingConfirm: Bool = false

    private var currentDate: Date {
        AgendaDateHelper.date(from: dateKey) ?? Date()
    }

    private var record: AgendaDayRecord {
        agendaStore.record(for: dateKey)
    }

    private var meetingsForDay: [AgendaMeetingNote] {
        record.meetings.sorted { $0.meetingDate < $1.meetingDate }
    }

    private var showsDrawingBar: Bool {
        workspaceMode != .text && toolPickerManager.isToolPickerVisible
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsDrawingBar {
                CustomDrawingToolbarView(manager: toolPickerManager)
            }

            if workspaceMode == .drawing {
                fullPageDrawingWorkspace
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        dayHeaderBanner
                        tasksSectionCard
                        meetingsSectionCard
                        keyboardNotesCard

                        if workspaceMode == .hybrid {
                            hybridDrawingPadCard
                        }
                    }
                    .padding(20)
                }
                .background(Color(uiColor: .systemGroupedBackground))
            }
        }
        .navigationTitle(AgendaDateHelper.shortDateLabel(for: currentDate))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Görünüm", selection: $workspaceMode) {
                    ForEach(AgendaWorkspaceMode.allCases) { mode in
                        Label(mode.displayName, systemImage: mode.systemImage)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 280)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if workspaceMode != .text {
                    Button {
                        drawingController.undo()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .disabled(!drawingController.canUndo)
                    .help("Geri Al")

                    Button {
                        drawingController.redo()
                    } label: {
                        Image(systemName: "arrow.uturn.forward")
                    }
                    .disabled(!drawingController.canRedo)
                    .help("Yinele")

                    Button {
                        toolPickerManager.isToolPickerVisible.toggle()
                    } label: {
                        Image(
                            systemName: toolPickerManager.isToolPickerVisible
                                ? "pencil.tip.crop.circle.fill"
                                : "pencil.tip.crop.circle"
                        )
                    }
                    .help("Kalem Çubuğunu Göster/Gizle")
                }

                Menu {
                    Button {
                        pencilOnlyCanvas.toggle()
                    } label: {
                        Label(
                            pencilOnlyCanvas ? "Sadece Apple Pencil (Açık)" : "Kalem + Parmak ile Çiz",
                            systemImage: pencilOnlyCanvas ? "applepencil.tip" : "hand.draw"
                        )
                    }

                    Button {
                        onCreateMeetingOnDate(currentDate)
                    } label: {
                        Label("Bu Güne Toplantı Ekle", systemImage: "person.badge.plus")
                    }

                    Divider()

                    Button(role: .destructive) {
                        showClearDrawingConfirm = true
                    } label: {
                        Label("Çizimi Temizle", systemImage: "eraser")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onAppear {
            syncToolSettings()
            dailyNoteDraft = record.dailyNoteText
        }
        .onChange(of: dateKey) { oldKey, newKey in
            drawingController.saveNow()
            agendaStore.updateDailyNoteText(dailyNoteDraft, for: oldKey)
            dailyNoteDraft = agendaStore.record(for: newKey).dailyNoteText
        }
        .onChange(of: dailyNoteDraft) { _, newValue in
            agendaStore.updateDailyNoteText(newValue, for: dateKey)
        }
        .onChange(of: appSettings.drawAndHoldEnabled) { _, _ in
            syncToolSettings()
        }
        .onChange(of: appSettings.pencilDoubleTapAction) { _, _ in
            syncToolSettings()
        }
        .onDisappear {
            drawingController.saveNow()
            agendaStore.updateDailyNoteText(dailyNoteDraft, for: dateKey)
        }
        .sheet(item: $taskBeingEdited) { task in
            AgendaEditTaskSheet(task: task) { newTitle, newTime in
                agendaStore.updateTask(
                    id: task.id,
                    in: dateKey,
                    title: newTitle,
                    timeLabel: newTime
                )
            }
        }
        .confirmationDialog(
            "Günlük Çizimi Temizle",
            isPresented: $showClearDrawingConfirm,
            titleVisibility: .visible
        ) {
            Button("Çizimi Sil", role: .destructive) {
                drawingController.clear()
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Bu güne ait el yazısı çizimleri temizlenecek; görevleriniz ve metin notlarınız korunacaktır.")
        }
    }

    // MARK: - Day Header Banner

    private var dayHeaderBanner: some View {
        let isToday = AgendaDateHelper.isToday(currentDate)
        let total = record.tasks.count
        let done = record.tasks.filter(\.isCompleted).count

        return HStack(spacing: 12) {
            Button {
                shiftDay(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(AgendaDateHelper.fullDayTitle(for: currentDate))
                        .font(.title3.weight(.bold))

                    if isToday {
                        Text("Bugün")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.accentColor))
                    }
                }

                Text(
                    total > 0
                        ? "\(done)/\(total) görev tamamlandı • \(meetingsForDay.count) toplantı"
                        : "\(meetingsForDay.count) toplantı • Görev veya not ekleyin"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                shiftDay(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Tasks Card

    private var tasksSectionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Yapılacaklar", systemImage: "checklist")
                    .font(.headline)
                Spacer()
                if !record.tasks.isEmpty {
                    Text("\(record.tasks.filter(\.isCompleted).count)/\(record.tasks.count)")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                }
            }

            AgendaQuickTaskAddBar(placeholder: "Yeni görev ekle...") { title, timeLabel in
                withAnimation(.easeInOut(duration: 0.16)) {
                    agendaStore.addTask(to: dateKey, title: title, timeLabel: timeLabel)
                }
            }

            if record.tasks.isEmpty {
                Text("Bu gün için henüz görev eklenmedi.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 8) {
                    ForEach(record.tasks) { task in
                        AgendaTaskRowView(
                            task: task,
                            onToggle: {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    agendaStore.toggleTask(id: task.id, in: dateKey)
                                }
                            },
                            onEdit: {
                                taskBeingEdited = task
                            },
                            onDelete: {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    agendaStore.deleteTask(id: task.id, in: dateKey)
                                }
                            }
                        )
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Meetings Card

    private var meetingsSectionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Günün Toplantıları", systemImage: "person.2.wave.2")
                    .font(.headline)
                Spacer()
                Button {
                    onCreateMeetingOnDate(currentDate)
                } label: {
                    Label("Toplantı Ekle", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if meetingsForDay.isEmpty {
                Text("Bu gün için kayıtlı toplantı notu yok.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(meetingsForDay) { meeting in
                        Button {
                            onOpenMeeting(meeting)
                        } label: {
                            HStack(spacing: 12) {
                                Text(AgendaDateHelper.timeString(for: meeting.meetingDate))
                                    .font(.caption.monospacedDigit().weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(Color.indigo)
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(meeting.displayTitle)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    if !meeting.participants.isEmpty {
                                        Text(meeting.participants)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer()

                                if !meeting.actionItems.isEmpty {
                                    Text("\(meeting.completedActionCount)/\(meeting.actionItems.count) aksiyon")
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Keyboard Notes Card

    private var keyboardNotesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Günlük Notlar (Klavye)", systemImage: "keyboard")
                .font(.headline)

            ZStack(alignment: .topLeading) {
                if dailyNoteDraft.isEmpty {
                    Text("Bugünle ilgili notlarınızı, özetleri veya hatırlatmaları klavye ile yazın...")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $dailyNoteDraft)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: workspaceMode == .text ? 260 : 140)
                    .padding(6)
            }
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemGroupedBackground))
            )
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Hybrid Apple Pencil Pad

    private var hybridDrawingPadCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Label("El Yazısı & Eskiz Alanı", systemImage: "applepencil.and.scribble")
                    .font(.headline)

                Spacer()

                Button {
                    pencilOnlyCanvas.toggle()
                } label: {
                    Label(
                        pencilOnlyCanvas ? "Sadece Kalem" : "Parmak Açık",
                        systemImage: pencilOnlyCanvas ? "applepencil.tip" : "hand.draw"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        workspaceMode = .drawing
                    }
                } label: {
                    Label("Tam Ekran", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            Text("Apple Pencil ile doğrudan çizin; parmağınızla sayfayı kaydırabilirsiniz.")
                .font(.caption)
                .foregroundStyle(.secondary)

            AgendaDrawingCanvasView(
                drawingURL: agendaStore.dayDrawingURL(for: dateKey),
                pencilOnlyMode: pencilOnlyCanvas,
                toolPickerManager: toolPickerManager,
                agendaStore: agendaStore,
                controller: drawingController
            )
            .frame(height: 540)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    private var fullPageDrawingWorkspace: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(AgendaDateHelper.fullDayTitle(for: currentDate))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    pencilOnlyCanvas.toggle()
                } label: {
                    Label(
                        pencilOnlyCanvas ? "Sadece Kalem" : "Kalem + Parmak",
                        systemImage: pencilOnlyCanvas ? "applepencil.tip" : "hand.draw"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(uiColor: .secondarySystemGroupedBackground))

            AgendaDrawingCanvasView(
                drawingURL: agendaStore.dayDrawingURL(for: dateKey),
                pencilOnlyMode: pencilOnlyCanvas,
                toolPickerManager: toolPickerManager,
                agendaStore: agendaStore,
                controller: drawingController
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
            .padding(14)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    // MARK: - Helpers

    private func shiftDay(by delta: Int) {
        let next = AgendaDateHelper.addingDays(delta, to: currentDate)
        dateKey = AgendaDateHelper.dateKey(for: next)
    }

    private func syncToolSettings() {
        toolPickerManager.drawAndHoldEnabled = appSettings.drawAndHoldEnabled
        toolPickerManager.pencilDoubleTapAction = appSettings.pencilDoubleTapAction
    }
}
