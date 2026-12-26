import Foundation
import Observation
import PencilKit

/// Local persistence store for the Agenda (Planner) module.
/// Stores date-keyed JSON files (`Documents/Agenda/YYYY-MM-DD.json`) and separate PencilKit
/// `.drawing` files (`day_YYYY-MM-DD.drawing` & `meeting_<UUID>.drawing`) atomically off the Main Thread.
@MainActor
@Observable
final class AgendaStore {
    var daysByKey: [String: AgendaDayRecord] = [:]
    var drawingFileNames: Set<String> = []
    var errorMessage: String?

    private let fileManager: FileManager
    let agendaDirectoryURL: URL

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    private static let writeQueue = DispatchQueue(
        label: "com.kewelhear.niranotes.agendaWrite",
        qos: .utility
    )

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager

        let baseDocs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.agendaDirectoryURL = baseDocs.appendingPathComponent("Agenda", isDirectory: true)

        let jsonEncoder = JSONEncoder()
        jsonEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        jsonEncoder.dateEncodingStrategy = .iso8601
        self.encoder = jsonEncoder

        let jsonDecoder = JSONDecoder()
        jsonDecoder.dateDecodingStrategy = .iso8601
        self.decoder = jsonDecoder

        ensureAgendaDirectory()
        loadAllRecordsFromDisk()
    }

    // MARK: - Directory & URLs

    private func ensureAgendaDirectory() {
        do {
            try fileManager.createDirectory(at: agendaDirectoryURL, withIntermediateDirectories: true)
        } catch {
            errorMessage = "Ajanda dizini oluşturulamadı: \(error.localizedDescription)"
        }
    }

    func dayJSONURL(for dateKey: String) -> URL {
        agendaDirectoryURL.appendingPathComponent("\(dateKey).json")
    }

    func dayDrawingURL(for dateKey: String) -> URL {
        agendaDirectoryURL.appendingPathComponent("day_\(dateKey).drawing")
    }

    func meetingDrawingURL(for meetingID: UUID) -> URL {
        agendaDirectoryURL.appendingPathComponent("meeting_\(meetingID.uuidString).drawing")
    }

    func hasDayDrawing(for dateKey: String) -> Bool {
        drawingFileNames.contains("day_\(dateKey).drawing")
    }

    func hasMeetingDrawing(for meetingID: UUID) -> Bool {
        drawingFileNames.contains("meeting_\(meetingID.uuidString).drawing")
    }

    // MARK: - Loading & Atomic Disk Persistence

    private func loadAllRecordsFromDisk() {
        guard let files = try? fileManager.contentsOfDirectory(
            at: agendaDirectoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        var loadedDays: [String: AgendaDayRecord] = [:]
        var foundDrawings = Set<String>()

        for fileURL in files {
            let ext = fileURL.pathExtension.lowercased()
            if ext == "json" {
                if let data = try? Data(contentsOf: fileURL),
                   let record = try? decoder.decode(AgendaDayRecord.self, from: data) {
                    loadedDays[record.dateKey] = record
                }
            } else if ext == "drawing" {
                foundDrawings.insert(fileURL.lastPathComponent)
            }
        }

        self.daysByKey = loadedDays
        self.drawingFileNames = foundDrawings
    }

    func flushPendingWrites() {
        Self.writeQueue.sync {}
    }

    private func persistDayRecord(_ record: AgendaDayRecord) {
        let url = dayJSONURL(for: record.dateKey)
        let dir = agendaDirectoryURL
        let shouldDeleteFile = record.isEmpty
        let encodedData = shouldDeleteFile ? nil : (try? encoder.encode(record))

        if shouldDeleteFile {
            daysByKey.removeValue(forKey: record.dateKey)
        } else {
            daysByKey[record.dateKey] = record
        }

        Self.writeQueue.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if shouldDeleteFile {
                if fm.fileExists(atPath: url.path) {
                    try? fm.removeItem(at: url)
                }
            } else if let encodedData {
                try? encodedData.write(to: url, options: [.atomic])
            }
        }
    }

    // MARK: - Queries

    func record(for dateKey: String) -> AgendaDayRecord {
        daysByKey[dateKey] ?? AgendaDayRecord(dateKey: dateKey)
    }

    func tasks(for dateKey: String) -> [AgendaTaskItem] {
        daysByKey[dateKey]?.tasks ?? []
    }

    func meetings(for dateKey: String) -> [AgendaMeetingNote] {
        (daysByKey[dateKey]?.meetings ?? []).sorted { $0.meetingDate < $1.meetingDate }
    }

    func meeting(id: UUID, dateKey: String) -> AgendaMeetingNote? {
        if let found = daysByKey[dateKey]?.meetings.first(where: { $0.id == id }) {
            return found
        }
        // Fallback lookup across all days in case dateKey was recently changed
        for record in daysByKey.values {
            if let found = record.meetings.first(where: { $0.id == id }) {
                return found
            }
        }
        return nil
    }

    var allMeetingsSorted: [AgendaMeetingNote] {
        daysByKey.values
            .flatMap(\.meetings)
            .sorted { $0.meetingDate > $1.meetingDate }
    }

    var todayPendingTaskCount: Int {
        let today = AgendaDateHelper.todayKey()
        return (daysByKey[today]?.tasks ?? []).filter { !$0.isCompleted }.count
    }

    func weekStats(startingFrom monday: Date) -> (completedTasks: Int, totalTasks: Int, meetingCount: Int) {
        let dates = AgendaDateHelper.weekDates(startingFrom: monday)
        var completed = 0
        var total = 0
        var meetings = 0
        for date in dates {
            let key = AgendaDateHelper.dateKey(for: date)
            if let rec = daysByKey[key] {
                total += rec.tasks.count
                completed += rec.tasks.filter(\.isCompleted).count
                meetings += rec.meetings.count
            }
        }
        return (completed, total, meetings)
    }

    // MARK: - Daily Tasks CRUD

    @discardableResult
    func addTask(
        to dateKey: String,
        title: String,
        timeLabel: String? = nil
    ) -> AgendaTaskItem? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let cleanedTime = timeLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTime = (cleanedTime?.isEmpty == false) ? cleanedTime : nil

        var rec = record(for: dateKey)
        let item = AgendaTaskItem(title: trimmed, isCompleted: false, timeLabel: finalTime)
        rec.tasks.append(item)
        rec.updatedAt = Date()
        persistDayRecord(rec)
        return item
    }

    func toggleTask(id: UUID, in dateKey: String) {
        var rec = record(for: dateKey)
        guard let idx = rec.tasks.firstIndex(where: { $0.id == id }) else { return }
        rec.tasks[idx].isCompleted.toggle()
        rec.updatedAt = Date()
        persistDayRecord(rec)
    }

    func updateTask(
        id: UUID,
        in dateKey: String,
        title: String,
        timeLabel: String?
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var rec = record(for: dateKey)
        guard let idx = rec.tasks.firstIndex(where: { $0.id == id }) else { return }
        let cleanedTime = timeLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        rec.tasks[idx].title = trimmed
        rec.tasks[idx].timeLabel = (cleanedTime?.isEmpty == false) ? cleanedTime : nil
        rec.updatedAt = Date()
        persistDayRecord(rec)
    }

    func deleteTask(id: UUID, in dateKey: String) {
        var rec = record(for: dateKey)
        rec.tasks.removeAll { $0.id == id }
        rec.updatedAt = Date()
        persistDayRecord(rec)
    }

    // MARK: - Daily Keyboard Notes

    func updateDailyNoteText(_ text: String, for dateKey: String) {
        var rec = record(for: dateKey)
        guard rec.dailyNoteText != text else { return }
        rec.dailyNoteText = text
        rec.updatedAt = Date()
        persistDayRecord(rec)
    }

    // MARK: - Meeting Notes CRUD

    @discardableResult
    func createMeeting(
        on date: Date = Date(),
        title: String = "",
        participants: String = ""
    ) -> AgendaMeetingNote {
        let key = AgendaDateHelper.dateKey(for: date)
        let meeting = AgendaMeetingNote(
            dateKey: key,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            meetingDate: date,
            participants: participants.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        var rec = record(for: key)
        rec.meetings.append(meeting)
        rec.updatedAt = Date()
        persistDayRecord(rec)
        return meeting
    }

    /// Saves edits to a meeting note. If the user changed `meetingDate` to another day,
    /// seamlessly moves the meeting between date JSON files while keeping its `.drawing` file intact.
    func updateMeeting(_ updated: AgendaMeetingNote, previousDateKey: String) {
        let newDateKey = AgendaDateHelper.dateKey(for: updated.meetingDate)
        var stamped = updated
        stamped.dateKey = newDateKey
        stamped.updatedAt = Date()

        if previousDateKey != newDateKey {
            var oldRec = record(for: previousDateKey)
            oldRec.meetings.removeAll { $0.id == stamped.id }
            oldRec.updatedAt = Date()
            persistDayRecord(oldRec)

            var newRec = record(for: newDateKey)
            if let existingIdx = newRec.meetings.firstIndex(where: { $0.id == stamped.id }) {
                newRec.meetings[existingIdx] = stamped
            } else {
                newRec.meetings.append(stamped)
            }
            newRec.updatedAt = Date()
            persistDayRecord(newRec)
        } else {
            var rec = record(for: newDateKey)
            if let idx = rec.meetings.firstIndex(where: { $0.id == stamped.id }) {
                rec.meetings[idx] = stamped
            } else {
                rec.meetings.append(stamped)
            }
            rec.updatedAt = Date()
            persistDayRecord(rec)
        }
    }

    func deleteMeeting(id: UUID, dateKey: String) {
        // Locate exact day key containing this meeting
        var targetKey = dateKey
        if daysByKey[dateKey]?.meetings.contains(where: { $0.id == id }) != true {
            if let foundKey = daysByKey.first(where: { $0.value.meetings.contains(where: { $0.id == id }) })?.key {
                targetKey = foundKey
            }
        }

        var rec = record(for: targetKey)
        rec.meetings.removeAll { $0.id == id }
        rec.updatedAt = Date()
        persistDayRecord(rec)

        let drawURL = meetingDrawingURL(for: id)
        drawingFileNames.remove(drawURL.lastPathComponent)
        Self.writeQueue.async {
            let fm = FileManager.default
            if fm.fileExists(atPath: drawURL.path) {
                try? fm.removeItem(at: drawURL)
            }
        }
    }

    // MARK: - Meeting Action Items CRUD

    func addMeetingActionItem(
        meetingID: UUID,
        dateKey: String,
        title: String,
        timeLabel: String? = nil
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var target = meeting(id: meetingID, dateKey: dateKey) else { return }
        let cleanedTime = timeLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = AgendaTaskItem(
            title: trimmed,
            isCompleted: false,
            timeLabel: (cleanedTime?.isEmpty == false) ? cleanedTime : nil
        )
        target.actionItems.append(item)
        updateMeeting(target, previousDateKey: target.dateKey)
    }

    func toggleMeetingActionItem(meetingID: UUID, dateKey: String, itemID: UUID) {
        guard var target = meeting(id: meetingID, dateKey: dateKey),
              let idx = target.actionItems.firstIndex(where: { $0.id == itemID }) else { return }
        target.actionItems[idx].isCompleted.toggle()
        updateMeeting(target, previousDateKey: target.dateKey)
    }

    func updateMeetingActionItem(
        meetingID: UUID,
        dateKey: String,
        itemID: UUID,
        title: String,
        timeLabel: String?
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              var target = meeting(id: meetingID, dateKey: dateKey),
              let idx = target.actionItems.firstIndex(where: { $0.id == itemID }) else { return }
        let cleanedTime = timeLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        target.actionItems[idx].title = trimmed
        target.actionItems[idx].timeLabel = (cleanedTime?.isEmpty == false) ? cleanedTime : nil
        updateMeeting(target, previousDateKey: target.dateKey)
    }

    func deleteMeetingActionItem(meetingID: UUID, dateKey: String, itemID: UUID) {
        guard var target = meeting(id: meetingID, dateKey: dateKey) else { return }
        target.actionItems.removeAll { $0.id == itemID }
        updateMeeting(target, previousDateKey: target.dateKey)
    }

    // MARK: - PencilKit Drawing Persistence

    nonisolated static func readDrawing(at url: URL) -> PKDrawing {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let drawing = try? PKDrawing(data: data) else {
            return PKDrawing()
        }
        return drawing
    }

    func saveDrawing(
        _ drawing: PKDrawing,
        to url: URL,
        synchronous: Bool = false
    ) {
        let dir = agendaDirectoryURL
        let isEmpty = drawing.strokes.isEmpty
        let fileName = url.lastPathComponent

        if isEmpty {
            drawingFileNames.remove(fileName)
        } else {
            drawingFileNames.insert(fileName)
        }

        let writeBlock = {
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if isEmpty {
                if fm.fileExists(atPath: url.path) {
                    try? fm.removeItem(at: url)
                }
            } else {
                let data = drawing.dataRepresentation()
                try? data.write(to: url, options: [.atomic])
            }
        }

        if synchronous {
            Self.writeQueue.sync(execute: writeBlock)
        } else {
            Self.writeQueue.async(execute: writeBlock)
        }
    }
}
