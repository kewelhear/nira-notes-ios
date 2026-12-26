import Foundation

enum AgendaTab: String, CaseIterable, Identifiable, Sendable {
    case weeklyCalendar
    case meetingNotes

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .weeklyCalendar: return "Haftalık Takvim"
        case .meetingNotes: return "Toplantı Notları"
        }
    }

    var systemImage: String {
        switch self {
        case .weeklyCalendar: return "calendar"
        case .meetingNotes: return "person.2.wave.2"
        }
    }
}

enum AgendaWorkspaceMode: String, CaseIterable, Identifiable, Sendable {
    case hybrid
    case text
    case drawing

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .hybrid: return "Hibrit"
        case .text: return "Metin"
        case .drawing: return "Çizim"
        }
    }

    var systemImage: String {
        switch self {
        case .hybrid: return "rectangle.split.1x2"
        case .text: return "keyboard"
        case .drawing: return "pencil.tip"
        }
    }
}

struct AgendaTaskItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var title: String
    var isCompleted: Bool
    var timeLabel: String?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        isCompleted: Bool = false,
        timeLabel: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.timeLabel = timeLabel
        self.createdAt = createdAt
    }
}

struct AgendaMeetingNote: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var dateKey: String
    var title: String
    var meetingDate: Date
    var participants: String
    var bodyText: String
    var actionItems: [AgendaTaskItem]
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        dateKey: String,
        title: String = "",
        meetingDate: Date = Date(),
        participants: String = "",
        bodyText: String = "",
        actionItems: [AgendaTaskItem] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.dateKey = dateKey
        self.title = title
        self.meetingDate = meetingDate
        self.participants = participants
        self.bodyText = bodyText
        self.actionItems = actionItems
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Adsız Toplantı" : trimmed
    }

    var completedActionCount: Int {
        actionItems.filter(\.isCompleted).count
    }
}

/// Persisted per calendar date at `Documents/Agenda/YYYY-MM-DD.json`.
struct AgendaDayRecord: Codable, Hashable, Sendable {
    var dateKey: String
    var tasks: [AgendaTaskItem]
    var dailyNoteText: String
    var meetings: [AgendaMeetingNote]
    var updatedAt: Date

    init(
        dateKey: String,
        tasks: [AgendaTaskItem] = [],
        dailyNoteText: String = "",
        meetings: [AgendaMeetingNote] = [],
        updatedAt: Date = Date()
    ) {
        self.dateKey = dateKey
        self.tasks = tasks
        self.dailyNoteText = dailyNoteText
        self.meetings = meetings
        self.updatedAt = updatedAt
    }

    var isEmpty: Bool {
        tasks.isEmpty
            && meetings.isEmpty
            && dailyNoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Navigation target wrapper for pushing a specific calendar day or meeting note inside `AgendaRootView`.
enum AgendaNavigationTarget: Hashable, Identifiable {
    case day(String)
    case meeting(id: UUID, dateKey: String)

    var id: String {
        switch self {
        case .day(let key): return "day_\(key)"
        case .meeting(let id, _): return "meeting_\(id.uuidString)"
        }
    }
}

/// Deterministic Monday-first calendar and Turkish date formatting helpers for the Agenda module.
enum AgendaDateHelper {
    static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Pazartesi
        cal.locale = Locale(identifier: "tr_TR")
        cal.timeZone = .current
        return cal
    }

    private static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let fullDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM yyyy, EEEE"
        return f
    }()

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMM yyyy"
        return f
    }()

    private static let weekdayNameFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "EEEE"
        return f
    }()

    private static let shortWeekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "EEE"
        return f
    }()

    private static let monthYearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "MMMM yyyy"
        return f
    }()

    private static let dayMonthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMM"
        return f
    }()

    static func dateKey(for date: Date) -> String {
        keyFormatter.string(from: date)
    }

    static func date(from dateKey: String) -> Date? {
        keyFormatter.date(from: dateKey)
    }

    static func todayKey() -> String {
        dateKey(for: Date())
    }

    static func isToday(_ date: Date) -> Bool {
        calendar.isDateInToday(date)
    }

    static func startOfWeek(containing date: Date) -> Date {
        let cal = calendar
        let startOfDay = cal.startOfDay(for: date)
        let weekday = cal.component(.weekday, from: startOfDay)
        // Sunday = 1 -> offset 6; Monday = 2 -> offset 0; ... Saturday = 7 -> offset 5
        let daysFromMonday = (weekday + 5) % 7
        return cal.date(byAdding: .day, value: -daysFromMonday, to: startOfDay) ?? startOfDay
    }

    static func weekDates(startingFrom monday: Date) -> [Date] {
        let cal = calendar
        let base = cal.startOfDay(for: monday)
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: base) }
    }

    static func addingDays(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func dayNumberString(for date: Date) -> String {
        "\(calendar.component(.day, from: date))"
    }

    static func weekdayName(for date: Date) -> String {
        weekdayNameFormatter.string(from: date).capitalized(with: Locale(identifier: "tr_TR"))
    }

    static func shortWeekdayName(for date: Date) -> String {
        shortWeekdayFormatter.string(from: date).capitalized(with: Locale(identifier: "tr_TR"))
    }

    static func fullDayTitle(for date: Date) -> String {
        fullDayFormatter.string(from: date).capitalized(with: Locale(identifier: "tr_TR"))
    }

    static func shortDateLabel(for date: Date) -> String {
        shortDateFormatter.string(from: date)
    }

    static func timeString(for date: Date) -> String {
        timeFormatter.string(from: date)
    }

    static func weekRangeTitle(startingFrom monday: Date) -> String {
        let sunday = addingDays(6, to: monday)
        let cal = calendar
        let sameMonth = cal.component(.month, from: monday) == cal.component(.month, from: sunday)
            && cal.component(.year, from: monday) == cal.component(.year, from: sunday)

        if sameMonth {
            let startDay = cal.component(.day, from: monday)
            let endDay = cal.component(.day, from: sunday)
            let monthYear = monthYearFormatter.string(from: monday).capitalized(with: Locale(identifier: "tr_TR"))
            return "\(startDay) – \(endDay) \(monthYear)"
        } else {
            let startStr = dayMonthFormatter.string(from: monday)
            let endStr = shortDateFormatter.string(from: sunday)
            return "\(startStr) – \(endStr)"
        }
    }

    /// Parses `"HH:mm"` into a `Date` anchored on `referenceDate`, or returns 09:00 on `referenceDate`.
    static func timeDate(from timeLabel: String?, on referenceDate: Date = Date()) -> Date {
        let cal = calendar
        if let label = timeLabel {
            let parts = label.split(separator: ":").compactMap { Int($0) }
            if parts.count == 2 {
                return cal.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: referenceDate) ?? referenceDate
            }
        }
        return cal.date(bySettingHour: 9, minute: 0, second: 0, of: referenceDate) ?? referenceDate
    }
}
