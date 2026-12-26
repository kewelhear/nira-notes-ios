import SwiftUI

/// Meeting Notes tab listing all meetings chronologically with search, quick creation,
/// action item progress, and handwritten sketch indicators.
struct MeetingNotesListView: View {
    @Bindable var agendaStore: AgendaStore
    let onOpenMeeting: (AgendaMeetingNote) -> Void
    let onCreateMeeting: () -> Void

    @State private var searchText: String = ""
    @State private var meetingToDelete: AgendaMeetingNote?

    private var filteredMeetings: [AgendaMeetingNote] {
        let all = agendaStore.allMeetingsSorted
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return all }
        return all.filter { meeting in
            meeting.title.localizedCaseInsensitiveContains(query)
                || meeting.participants.localizedCaseInsensitiveContains(query)
                || meeting.bodyText.localizedCaseInsensitiveContains(query)
                || meeting.actionItems.contains(where: { $0.title.localizedCaseInsensitiveContains(query) })
        }
    }

    private let columns = [
        GridItem(.adaptive(minimum: 320, maximum: 520), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                headerBar

                if filteredMeetings.isEmpty {
                    emptyStateCard
                } else {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(filteredMeetings) { meeting in
                            meetingCard(meeting)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .confirmationDialog(
            "Toplantı Notunu Sil",
            isPresented: Binding(
                get: { meetingToDelete != nil },
                set: { if !$0 { meetingToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Kalıcı Olarak Sil", role: .destructive) {
                if let meeting = meetingToDelete {
                    agendaStore.deleteMeeting(id: meeting.id, dateKey: meeting.dateKey)
                }
                meetingToDelete = nil
            }
            Button("Vazgeç", role: .cancel) {
                meetingToDelete = nil
            }
        } message: {
            if let meeting = meetingToDelete {
                Text("\"\(meeting.displayTitle)\" toplantı notu, aksiyon maddeleri ve el yazısı çizimleri silinecek.")
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Toplantı, katılımcı veya not ara...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )

            Button(action: onCreateMeeting) {
                Label("Yeni Toplantı", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
    }

    private func meetingCard(_ meeting: AgendaMeetingNote) -> some View {
        let hasDrawing = agendaStore.hasMeetingDrawing(for: meeting.id)
        let bodyPreview = meeting.bodyText.trimmingCharacters(in: .whitespacesAndNewlines)

        return Button {
            onOpenMeeting(meeting)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar")
                            .font(.caption2)
                        Text(AgendaDateHelper.shortDateLabel(for: meeting.meetingDate))
                        Text("•")
                        Text(AgendaDateHelper.timeString(for: meeting.meetingDate))
                    }
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Color.indigo)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.indigo.opacity(0.12)))

                    Spacer()

                    if hasDrawing {
                        Label("Çizim", systemImage: "pencil.tip")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                    }

                    if !meeting.actionItems.isEmpty {
                        Label("\(meeting.completedActionCount)/\(meeting.actionItems.count)", systemImage: "checklist")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
                    }
                }

                Text(meeting.displayTitle)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if !meeting.participants.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "person.2")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(meeting.participants)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if !bodyPreview.isEmpty {
                    Text(bodyPreview)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                } else {
                    Text("Not eklemek veya Apple Pencil ile şema çizmek için dokunun...")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
                    )
            )
            .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                onOpenMeeting(meeting)
            } label: {
                Label("Toplantıyı Aç", systemImage: "arrow.up.right.square")
            }

            Divider()

            Button(role: .destructive) {
                meetingToDelete = meeting
            } label: {
                Label("Toplantıyı Sil", systemImage: "trash")
            }
        }
    }

    private var emptyStateCard: some View {
        VStack(spacing: 14) {
            Image(systemName: searchText.isEmpty ? "person.2.wave.2" : "magnifyingglass")
                .font(.system(size: 40))
                .foregroundStyle(Color.indigo.opacity(0.75))

            Text(searchText.isEmpty ? "Henüz Toplantı Notu Yok" : "Eşleşen Toplantı Bulunamadı")
                .font(.headline)

            Text(
                searchText.isEmpty
                    ? "Klavye ile toplantı gündemini, katılımcıları ve aksiyon maddelerini yazın; Apple Pencil ile doğrudan diyagram ve eskiz çizin."
                    : "Arama kriterlerinizi değiştirerek tekrar deneyin."
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 420)

            if searchText.isEmpty {
                Button(action: onCreateMeeting) {
                    Label("Yeni Toplantı Oluştur", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 48)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }
}

// MARK: - Hybrid Meeting Note Detail View (Keyboard + Action Items + Apple Pencil)

struct MeetingNoteDetailView: View {
    let meetingID: UUID
    @State var currentDateKey: String
    @Bindable var agendaStore: AgendaStore
    @Bindable var appSettings: AppSettingsStore

    @Environment(\.dismiss) private var dismiss

    @State private var workspaceMode: AgendaWorkspaceMode = .hybrid
    @State private var pencilOnlyCanvas: Bool = true
    @State private var toolPickerManager = WorkspaceToolPickerManager()
    @State private var drawingController = AgendaDrawingController()

    @State private var titleDraft: String = ""
    @State private var dateDraft: Date = Date()
    @State private var participantsDraft: String = ""
    @State private var bodyDraft: String = ""
    @State private var hasLoadedDraft: Bool = false

    @State private var actionBeingEdited: AgendaTaskItem?
    @State private var showClearDrawingConfirm: Bool = false
    @State private var showDeleteMeetingConfirm: Bool = false

    private var liveMeeting: AgendaMeetingNote? {
        agendaStore.meeting(id: meetingID, dateKey: currentDateKey)
    }

    private var actionItems: [AgendaTaskItem] {
        liveMeeting?.actionItems ?? []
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
                        meetingMetadataCard
                        meetingNotesEditorCard
                        meetingActionItemsCard

                        if workspaceMode == .hybrid {
                            hybridDrawingPadCard
                        }
                    }
                    .padding(20)
                }
                .background(Color(uiColor: .systemGroupedBackground))
            }
        }
        .navigationTitle(titleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Toplantı Notu" : titleDraft)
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

                    Button(role: .destructive) {
                        showClearDrawingConfirm = true
                    } label: {
                        Label("Çizimi Temizle", systemImage: "eraser")
                    }

                    Divider()

                    Button(role: .destructive) {
                        showDeleteMeetingConfirm = true
                    } label: {
                        Label("Toplantıyı Sil", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onAppear {
            syncToolSettings()
            loadDraftFromStore()
        }
        .onChange(of: titleDraft) { _, _ in saveDraftToStore() }
        .onChange(of: dateDraft) { _, _ in saveDraftToStore() }
        .onChange(of: participantsDraft) { _, _ in saveDraftToStore() }
        .onChange(of: bodyDraft) { _, _ in saveDraftToStore() }
        .onChange(of: appSettings.drawAndHoldEnabled) { _, _ in syncToolSettings() }
        .onChange(of: appSettings.pencilDoubleTapAction) { _, _ in syncToolSettings() }
        .onDisappear {
            saveDraftToStore()
            drawingController.saveNow()
        }
        .sheet(item: $actionBeingEdited) { item in
            AgendaEditTaskSheet(task: item) { newTitle, newTime in
                agendaStore.updateMeetingActionItem(
                    meetingID: meetingID,
                    dateKey: currentDateKey,
                    itemID: item.id,
                    title: newTitle,
                    timeLabel: newTime
                )
            }
        }
        .confirmationDialog(
            "Toplantı Çizimini Temizle",
            isPresented: $showClearDrawingConfirm,
            titleVisibility: .visible
        ) {
            Button("Çizimi Sil", role: .destructive) {
                drawingController.clear()
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Bu toplantıya ait el yazısı çizimleri temizlenecek; metin notlarınız ve aksiyon maddeleriniz korunacaktır.")
        }
        .confirmationDialog(
            "Toplantı Notunu Sil",
            isPresented: $showDeleteMeetingConfirm,
            titleVisibility: .visible
        ) {
            Button("Kalıcı Olarak Sil", role: .destructive) {
                agendaStore.deleteMeeting(id: meetingID, dateKey: currentDateKey)
                dismiss()
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Bu toplantı notu, aksiyon maddeleri ve el yazısı çizimleri kalıcı olarak silinecek.")
        }
    }

    // MARK: - Metadata Header Card

    private var meetingMetadataCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("Toplantı başlığı...", text: $titleDraft)
                .font(.title2.weight(.bold))
                .textFieldStyle(.plain)

            Divider()

            HStack(spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: "calendar.badge.clock")
                        .foregroundStyle(Color.indigo)
                    DatePicker(
                        "Tarih ve Saat",
                        selection: $dateDraft,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .labelsHidden()
                    .datePickerStyle(.compact)
                }

                Spacer()
            }

            HStack(spacing: 10) {
                Image(systemName: "person.2")
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                TextField("Katılımcılar (ör. Ahmet, Zeynep, Prof. Demir...)", text: $participantsDraft)
                    .font(.subheadline)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemGroupedBackground))
            )
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Keyboard TextEditor Card

    private var meetingNotesEditorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Toplantı Notları (Klavye)", systemImage: "doc.text")
                .font(.headline)

            ZStack(alignment: .topLeading) {
                if bodyDraft.isEmpty {
                    Text("Gündem maddeleri, konuşulan konular, kararlar ve notlarınızı yazın...")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $bodyDraft)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: workspaceMode == .text ? 280 : 165)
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

    // MARK: - Action Items Card

    private var meetingActionItemsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Aksiyon & Yapılacaklar", systemImage: "checklist")
                    .font(.headline)
                Spacer()
                if !actionItems.isEmpty {
                    Text("\(actionItems.filter(\.isCompleted).count)/\(actionItems.count)")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                }
            }

            AgendaQuickTaskAddBar(placeholder: "Aksiyon maddesi veya görev ekle...") { title, timeLabel in
                saveDraftToStore()
                withAnimation(.easeInOut(duration: 0.16)) {
                    agendaStore.addMeetingActionItem(
                        meetingID: meetingID,
                        dateKey: currentDateKey,
                        title: title,
                        timeLabel: timeLabel
                    )
                }
            }

            if actionItems.isEmpty {
                Text("Bu toplantı için henüz aksiyon maddesi eklenmedi.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 8) {
                    ForEach(actionItems) { item in
                        AgendaTaskRowView(
                            task: item,
                            onToggle: {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    agendaStore.toggleMeetingActionItem(
                                        meetingID: meetingID,
                                        dateKey: currentDateKey,
                                        itemID: item.id
                                    )
                                }
                            },
                            onEdit: {
                                actionBeingEdited = item
                            },
                            onDelete: {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    agendaStore.deleteMeetingActionItem(
                                        meetingID: meetingID,
                                        dateKey: currentDateKey,
                                        itemID: item.id
                                    )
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

    // MARK: - Hybrid Apple Pencil Pad

    private var hybridDrawingPadCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Label("Şema & El Yazısı Alanı (Apple Pencil)", systemImage: "applepencil.and.scribble")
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

            Text("Apple Pencil ile diyagram, tablo veya el yazısı notlarınızı çizin; parmağınızla kaydırmaya devam edin.")
                .font(.caption)
                .foregroundStyle(.secondary)

            AgendaDrawingCanvasView(
                drawingURL: agendaStore.meetingDrawingURL(for: meetingID),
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
                Text(titleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Toplantı Eskizi" : titleDraft)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("•")
                    .foregroundStyle(.tertiary)
                Text("\(AgendaDateHelper.shortDateLabel(for: dateDraft)) \(AgendaDateHelper.timeString(for: dateDraft))")
                    .font(.caption.monospacedDigit())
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
                drawingURL: agendaStore.meetingDrawingURL(for: meetingID),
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

    // MARK: - Persistence Helpers

    private func loadDraftFromStore() {
        guard !hasLoadedDraft else { return }
        if let existing = liveMeeting {
            titleDraft = existing.title
            dateDraft = existing.meetingDate
            participantsDraft = existing.participants
            bodyDraft = existing.bodyText
            currentDateKey = existing.dateKey
        }
        hasLoadedDraft = true
    }

    private func saveDraftToStore() {
        guard hasLoadedDraft, var existing = liveMeeting else { return }
        let oldKey = existing.dateKey
        existing.title = titleDraft
        existing.meetingDate = dateDraft
        existing.participants = participantsDraft
        existing.bodyText = bodyDraft
        agendaStore.updateMeeting(existing, previousDateKey: oldKey)
        currentDateKey = AgendaDateHelper.dateKey(for: dateDraft)
    }

    private func syncToolSettings() {
        toolPickerManager.drawAndHoldEnabled = appSettings.drawAndHoldEnabled
        toolPickerManager.pencilDoubleTapAction = appSettings.pencilDoubleTapAction
    }
}
