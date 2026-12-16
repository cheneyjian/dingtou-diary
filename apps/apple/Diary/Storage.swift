import CoreFoundation
import Foundation
import SwiftData

enum Category: String, CaseIterable, Codable {
    case reading, exercise, investment, friends, family
}

@Model
final class Entry {
    @Attribute(.unique) var id: String
    var categoryRaw: String
    var occurredAt: Date
    var timeZoneID: String
    var note: String
    var durationMinutes: Int?
    var workoutData: Data? = nil
    var readingData: Data? = nil
    var createdAt: Date
    var updatedAt: Date

    init(id: String, categoryRaw: String, occurredAt: Date, timeZoneID: String,
         note: String, durationMinutes: Int?, createdAt: Date, updatedAt: Date) {
        self.id = id
        self.categoryRaw = categoryRaw
        self.occurredAt = occurredAt
        self.timeZoneID = timeZoneID
        self.note = note
        self.durationMinutes = durationMinutes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

extension Entry {
    // A corrupt payload still belongs to its original category; never unlock it on decode failure.
    var hasWorkoutDetail: Bool { workoutData != nil }
    var requiredCategory: Category? { hasWorkoutDetail ? .exercise : (readingData == nil ? nil : .reading) }
}

private enum StoreError: LocalizedError {
    case invalid(String), unsupportedVersion, conflict(String), pendingChanges, wrongContext

    var errorDescription: String? {
        switch self {
        case .invalid(let field): return "数据格式无效：\(field)。"
        case .unsupportedVersion: return "不支持此备份版本。"
        case .conflict(let id): return "记录 \(id) 的内容存在冲突，未导入任何记录。"
        case .pendingChanges: return "有尚未保存的更改，请先保存或取消。"
        case .wrongContext: return "记录不属于当前数据库。"
        }
    }
}

enum BackupFormat {
    static let utc: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.gregorianStartDate = Date.distantPast
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
        formatter.isLenient = false
        return formatter
    }()

    static func parseDate(_ value: Any?, field: String) throws -> Date {
        guard let text = value as? String, text.utf8.count == 24,
              let date = utc.date(from: text), utc.string(from: date) == text else {
            throw StoreError.invalid(field)
        }
        return date
    }

    // Keep local timestamps at wire precision, so a device can re-import its own backup.
    static func milliseconds(_ date: Date) throws -> Date {
        guard date.timeIntervalSinceReferenceDate.isFinite else { throw StoreError.invalid("日期") }
        let result = try parseDate(utc.string(from: date), field: "日期")
        guard abs(result.timeIntervalSince(date)) < 0.001 else { throw StoreError.invalid("日期") }
        return result
    }

    static func validate(zone: String, duration: Int?) throws {
        // Foundation also accepts made-up GMT offsets/abbreviations. Require a real
        // zoneinfo entry, including IANA links omitted by knownTimeZoneIdentifiers.
        guard zone == "UTC" || NSTimeZone(name: zone)?.data.isEmpty == false else {
            throw StoreError.invalid("timeZoneID")
        }
        if let duration, !(1...Int(Int32.max)).contains(duration) {
            throw StoreError.invalid("durationMinutes")
        }
    }

    static func integer(_ value: Any?, field: String) throws -> Int {
        guard let number = value as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(), !CFNumberIsFloatType(number),
              let integer = Int(number.stringValue) else { throw StoreError.invalid(field) }
        return integer
    }

    fileprivate static func decode(_ data: Data) throws -> [BackupEntry] {
        guard String(data: data, encoding: .utf8) != nil, !data.contains(0) else {
            throw StoreError.invalid("UTF-8")
        }
        // JSONSerialization tolerates trailing commas even when JSON5 is off.
        var quoted = false, escaped = false, afterComma = false
        for byte in data {
            if quoted {
                if escaped { escaped = false }
                else if byte == 0x5c { escaped = true }
                else if byte == 0x22 { quoted = false }
            } else {
                if [9, 10, 13, 32].contains(byte) { continue }
                if afterComma && (byte == 0x5d || byte == 0x7d) { throw StoreError.invalid("JSON") }
                afterComma = byte == 0x2c
                quoted = byte == 0x22
            }
        }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StoreError.invalid("JSON")
        }
        let version = try integer(object["schemaVersion"], field: "schemaVersion")
        guard (1...3).contains(version) else { throw StoreError.unsupportedVersion }
        guard let rows = object["entries"] as? [[String: Any]] else { throw StoreError.invalid("entries") }
        return try rows.map { try BackupEntry(json: $0, version: version) }
    }
}

private struct BackupWorkout {
    let log: WorkoutLog
    let data: Data

    init(json: Any) throws {
        guard let object = json as? [String: Any], object.keys.count == 1,
              let sets = object["sets"] as? [[String: Any]], (1...WorkoutLog.maxSets).contains(sets.count) else {
            throw StoreError.invalid("workout.sets")
        }
        // Check the wire types before Codable or NSNumber bridging can coerce them.
        log = WorkoutLog(sets: try sets.map { row in
            guard row.keys.allSatisfy({ ["exerciseID", "reps", "weightGrams"].contains($0) }),
                  let id = row["exerciseID"] as? String else { throw StoreError.invalid("workout.sets") }
            let reps = try BackupFormat.integer(row["reps"], field: "reps")
            let weight = try row["weightGrams"].flatMap { value -> Int? in
                value is NSNull ? nil : try BackupFormat.integer(value, field: "weightGrams")
            }
            return WorkoutSet(exerciseID: id, reps: reps, weightGrams: weight)
        })
        data = try log.validatedData()
    }

    init(data: Data) throws {
        self.log = try WorkoutLog.decode(data)
        self.data = data
    }

    var json: [String: Any] {
        ["sets": log.sets.map { set -> [String: Any] in
            ["exerciseID": set.exerciseID, "reps": set.reps,
             "weightGrams": set.weightGrams.map(NSNumber.init(value:)) as Any? ?? NSNull()]
        }]
    }
}

// A detached snapshot: parsing and conflict checks never mutate a managed Entry.
private struct BackupEntry {
    let id: String
    let categoryRaw: String
    let occurredAt: Date
    let timeZoneID: String
    let note: String
    let durationMinutes: Int?
    let createdAt: Date
    let updatedAt: Date

    let workout: BackupWorkout?
    let reading: ReadingLog?

    init(json: [String: Any], version: Int) throws {
        guard let id = json["id"] as? String, let uuid = UUID(uuidString: id),
              uuid.uuidString.lowercased() == id else { throw StoreError.invalid("id") }
        guard let category = json["category"] as? String, Category(rawValue: category) != nil else {
            throw StoreError.invalid("category")
        }
        guard let zone = json["timeZoneID"] as? String else { throw StoreError.invalid("timeZoneID") }
        guard let note = json["note"] as? String else { throw StoreError.invalid("note") }
        self.id = id
        categoryRaw = category
        occurredAt = try BackupFormat.parseDate(json["occurredAt"], field: "occurredAt")
        timeZoneID = zone
        self.note = note
        durationMinutes = json["durationMinutes"] is NSNull ? nil : try BackupFormat.integer(json["durationMinutes"], field: "durationMinutes")
        createdAt = try BackupFormat.parseDate(json["createdAt"], field: "createdAt")
        updatedAt = try BackupFormat.parseDate(json["updatedAt"], field: "updatedAt")
        try BackupFormat.validate(zone: zone, duration: durationMinutes)
        if let value = json["workout"] {
            guard version >= 2, category == Category.exercise.rawValue else { throw StoreError.invalid("workout") }
            workout = try BackupWorkout(json: value)
        } else {
            workout = nil
        }
        if let value = json["reading"] {
            guard version == 3, category == Category.reading.rawValue else { throw StoreError.invalid("reading") }
            reading = try ReadingLog.parse(value)
        } else { reading = nil }
    }

    init(_ entry: Entry) throws {
        id = entry.id
        categoryRaw = entry.categoryRaw
        occurredAt = entry.occurredAt
        timeZoneID = entry.timeZoneID
        note = entry.note
        durationMinutes = entry.durationMinutes
        createdAt = entry.createdAt
        updatedAt = entry.updatedAt
        if entry.workoutData != nil && categoryRaw != Category.exercise.rawValue { throw StoreError.invalid("workout") }
        workout = try entry.workoutData.map(BackupWorkout.init(data:))
        if entry.readingData != nil && categoryRaw != Category.reading.rawValue { throw StoreError.invalid("reading") }
        reading = try entry.readingLog()
    }

    func matches(_ other: BackupEntry) -> Bool {
        id == other.id && categoryRaw == other.categoryRaw && occurredAt == other.occurredAt &&
        timeZoneID == other.timeZoneID && note.utf8.elementsEqual(other.note.utf8) &&
        durationMinutes == other.durationMinutes && createdAt == other.createdAt && updatedAt == other.updatedAt &&
        workout?.log == other.workout?.log && reading == other.reading
    }

    var json: [String: Any] {
        var row: [String: Any] = ["id": id, "category": categoryRaw, "occurredAt": BackupFormat.utc.string(from: occurredAt),
         "timeZoneID": timeZoneID, "note": note, "durationMinutes": durationMinutes.map(NSNumber.init(value:)) as Any? ?? NSNull(),
         "createdAt": BackupFormat.utc.string(from: createdAt), "updatedAt": BackupFormat.utc.string(from: updatedAt)]
        row["workout"] = workout?.json
        row["reading"] = reading?.json
        return row
    }

    func makeEntry() throws -> Entry {
        let entry = Entry(id: id, categoryRaw: categoryRaw, occurredAt: occurredAt, timeZoneID: timeZoneID,
                          note: note, durationMinutes: durationMinutes, createdAt: createdAt, updatedAt: updatedAt)
        entry.workoutData = workout?.data
        entry.readingData = try reading?.validatedData()
        return entry
    }
}

@MainActor
struct DiaryStore {
    let context: ModelContext

    static func normalizedDate(_ date: Date) throws -> Date {
        try BackupFormat.milliseconds(date)
    }

    func save(existing: Entry?, category: Category, occurredAt: Date, timeZoneID: String,
              note: String, durationMinutes: Int?, reading: ReadingLog? = nil) throws -> Entry {
        try BackupFormat.validate(zone: timeZoneID, duration: durationMinutes)
        let occurred = try Self.normalizedDate(occurredAt)
        let now = try Self.normalizedDate(Date())
        if let existing, existing.modelContext !== context { throw StoreError.wrongContext }
        if let required = existing?.requiredCategory, category != required {
            throw StoreError.invalid("有明细的记录只能保存在\(required.title)分类")
        }
        let readingData = try reading?.validatedData()
        if let reading {
            guard category == .reading else { throw StoreError.invalid("reading") }
            let records = try context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.readingData != nil }))
            try ReadingLog.validateLinks(try records.compactMap { try $0.readingLog() } + [reading])
        }
        let entry = existing ?? Entry(id: UUID().uuidString.lowercased(), categoryRaw: category.rawValue,
                                      occurredAt: occurred, timeZoneID: timeZoneID, note: note,
                                      durationMinutes: durationMinutes, createdAt: now, updatedAt: now)
        try context.commitDiaryChanges {
            if let readingData { entry.readingData = readingData }
            if existing == nil {
                context.insert(entry)
            } else {
                entry.categoryRaw = category.rawValue
                entry.occurredAt = occurred
                entry.timeZoneID = timeZoneID
                entry.note = note
                entry.durationMinutes = durationMinutes
                entry.updatedAt = now
            }
        }
        return entry
    }

    func remove(_ entry: Entry) throws {
        guard entry.modelContext === context else { throw StoreError.wrongContext }
        try context.commitDiaryChanges { context.delete(entry) }
    }

    func exportData() throws -> Data {
        let entries = try context.fetch(FetchDescriptor<Entry>(sortBy: [SortDescriptor(\Entry.id)]))
        let rows = try entries.map(BackupEntry.init(_:))
        let readings = rows.compactMap(\.reading)
        try ReadingLog.validateLinks(readings)
        let version = readings.isEmpty ? (rows.contains { $0.workout != nil } ? 2 : 1) : 3
        return try JSONSerialization.data(withJSONObject: ["schemaVersion": version, "entries": rows.map(\.json)],
                                          options: [.sortedKeys, .prettyPrinted])
    }

    func importData(_ data: Data) throws -> (inserted: Int, skipped: Int) {
        let rows = try BackupFormat.decode(data)
        var known = [String: BackupEntry]()
        for entry in try context.fetch(FetchDescriptor<Entry>()) { known[entry.id] = try BackupEntry(entry) }
        var additions = [BackupEntry]()
        for row in rows {
            if let previous = known[row.id] {
                guard previous.matches(row) else { throw StoreError.conflict(row.id) }
            } else {
                additions.append(row)
                known[row.id] = row
            }
        }
        if !additions.isEmpty {
            try ReadingLog.validateLinks(known.values.compactMap(\.reading))
            let entries = try additions.map { try $0.makeEntry() }
            try context.commitDiaryChanges { for entry in entries { context.insert(entry) } }
        }
        return (additions.count, rows.count - additions.count)
    }
}

extension ModelContext {
    // Never save or roll back unrelated edits. Only mutate after validation succeeds.
    @MainActor func commitDiaryChanges(_ changes: () -> Void) throws {
        guard !hasChanges else { throw StoreError.pendingChanges }
        changes()
        do { try save() } catch { rollback(); throw error }
    }
}
