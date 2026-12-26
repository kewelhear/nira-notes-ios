import SwiftUI

/// Top-level Agenda (Planner) module screen with Segmented Picker ("Haftalık Takvim" / "Toplantı Notları")
/// and full-width NavigationStack destinations for hybrid Day Detail and Meeting Note workspaces.
struct AgendaRootView: View {
    @Bindable var agendaStore: AgendaStore
    @Bindable var appSettings: AppSettingsStore

    @State private var selectedTab: AgendaTab = .weeklyCalendar
    @State private var selectedWeekStart: Date = AgendaDateHelper.startOfWeek(containing: Date())
    @State private var navPath: [AgendaNavigationTarget] = []

    var body: some View {
        NavigationStack(path: $navPath) {
            VStack(spacing: 0) {
                // Segmented top switcher
                HStack(spacing: 12) {
                    Picker("Ajanda Görünümü", selection: $selectedTab) {
                        ForEach(AgendaTab.allCases) { tab in
                            Label(tab.displayName, systemImage: tab.systemImage)
                                .tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 380)

                    Spacer(minLength: 8)

                    Button {
                        navPath.append(.day(AgendaDateHelper.todayKey()))
                    } label: {
                        Label("Bugünün Sayfası", systemImage: "sun.max")
                            .font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        createAndOpenMeeting(on: Date())
                    } label: {
                        Label("Yeni Toplantı", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.bar)

                Divider()

                Group {
                    switch selectedTab {
                    case .weeklyCalendar:
                        WeeklyCalendarView(
                            agendaStore: agendaStore,
                            selectedWeekStart: $selectedWeekStart,
                            onOpenDay: { dateKey in
                                navPath.append(.day(dateKey))
                            },
                            onOpenMeeting: { meeting in
                                navPath.append(.meeting(id: meeting.id, dateKey: meeting.dateKey))
                            },
                            onCreateMeetingOnDate: { date in
                                createAndOpenMeeting(on: date)
                            }
                        )

                    case .meetingNotes:
                        MeetingNotesListView(
                            agendaStore: agendaStore,
                            onOpenMeeting: { meeting in
                                navPath.append(.meeting(id: meeting.id, dateKey: meeting.dateKey))
                            },
                            onCreateMeeting: {
                                createAndOpenMeeting(on: Date())
                            }
                        )
                    }
                }
            }
            .navigationTitle("Ajanda")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: AgendaNavigationTarget.self) { target in
                switch target {
                case .day(let dateKey):
                    AgendaDayDetailView(
                        dateKey: dateKey,
                        agendaStore: agendaStore,
                        appSettings: appSettings,
                        onOpenMeeting: { meeting in
                            navPath.append(.meeting(id: meeting.id, dateKey: meeting.dateKey))
                        },
                        onCreateMeetingOnDate: { date in
                            createAndOpenMeeting(on: date)
                        }
                    )

                case .meeting(let id, let dateKey):
                    MeetingNoteDetailView(
                        meetingID: id,
                        currentDateKey: dateKey,
                        agendaStore: agendaStore,
                        appSettings: appSettings
                    )
                }
            }
        }
        .alert("Ajanda Hatası", isPresented: Binding(
            get: { agendaStore.errorMessage != nil },
            set: { if !$0 { agendaStore.errorMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) {
                agendaStore.errorMessage = nil
            }
        } message: {
            Text(agendaStore.errorMessage ?? "")
        }
    }

    private func createAndOpenMeeting(on date: Date) {
        let cal = AgendaDateHelper.calendar
        let nowComponents = cal.dateComponents([.hour, .minute], from: Date())
        let targetDate = cal.date(
            bySettingHour: nowComponents.hour ?? 10,
            minute: nowComponents.minute ?? 0,
            second: 0,
            of: date
        ) ?? date

        let created = agendaStore.createMeeting(on: targetDate)
        navPath.append(.meeting(id: created.id, dateKey: created.dateKey))
    }
}
