import Foundation
import SwiftData
import XCTest
@testable import Diary

final class WorkoutBackupTests: XCTestCase {
    @MainActor private func store() throws -> DiaryStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try DiaryStore(context: ModelContext(ModelContainer(for: Entry.self, configurations: config)))
    }

    private let first = "00000000-0000-4000-8000-000000000001"
    private let second = "00000000-0000-4000-8000-000000000002"
    private let bench = #"{"exerciseID":"benchPress","reps":8,"weightGrams":35000}"#
    private let push = #"{"exerciseID":"pushUp","reps":10}"#
    private let pushNull = #"{"weightGrams":null,"reps":10,"exerciseID":"pushUp"}"#

    // Build wire text, not NSNumber: integer spellings (2 vs 2.0 vs 2e0) matter.
    private func row(_ id: String, category: String = "exercise", workout: String? = nil) -> String {
        let detail = workout.map { ",\"workout\":" + $0 } ?? ""
        return """
        {"id":"\(id)","category":"\(category)","occurredAt":"2026-01-02T03:04:05.006Z",
         "timeZoneID":"UTC","note":"","durationMinutes":null,"createdAt":"2026-01-02T03:04:05.006Z",
         "updatedAt":"2026-01-02T03:04:05.006Z"\(detail)}
        """
    }

    private func sets(_ rows: String...) -> String { "{\"sets\":[" + rows.joined(separator: ",") + "]}" }
    private func file(_ version: Int, _ rows: String...) -> Data {
        Data("{\"schemaVersion\":\(version),\"entries\":[\(rows.joined(separator: ","))]}".utf8)
    }
    private func object(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @MainActor func testMixedRoundTripThroughFreshStoreAndSemanticDuplicates() throws {
        let source = try store()
        let plain = row(second)
        XCTAssertEqual(try source.importData(file(1, plain)).inserted, 1)
        let workout = row(first, workout: sets(bench, push))
        let same = row(first, workout: sets(bench, pushNull))
        let counts = try source.importData(file(2, workout, plain, same))
        XCTAssertEqual(counts.inserted, 1)
        XCTAssertEqual(counts.skipped, 2)

        let exported = try source.exportData()
        let json = try object(exported)
        XCTAssertEqual(json["schemaVersion"] as? Int, 2)
        let rows = try XCTUnwrap(json["entries"] as? [[String: Any]])
        let plainRow = try XCTUnwrap(rows.first { $0["id"] as? String == second })
        XCTAssertNil(plainRow["workout"])
        let target = try store()
        XCTAssertEqual(try target.importData(exported).inserted, 2)
        let reader = ModelContext(target.context.container)
        let entry = try XCTUnwrap(reader.fetch(FetchDescriptor<Entry>()).first { $0.id == first })
        let restored = try WorkoutLog.decode(XCTUnwrap(entry.workoutData))
        XCTAssertEqual(restored.sets, [WorkoutSet(exerciseID: "benchPress", reps: 8, weightGrams: 35000),
                                       WorkoutSet(exerciseID: "pushUp", reps: 10, weightGrams: nil)])
        // Same local sets encoded with a missing weight key and different whitespace.
        // Comparing normalized incoming bytes with raw local bytes would conflict.
        entry.workoutData = Data((" \n" + sets(bench, push)).utf8)
        try reader.save()
        let reopened = DiaryStore(context: ModelContext(reader.container))
        XCTAssertEqual(try reopened.importData(file(2, same)).skipped, 1)
        XCTAssertEqual(try target.exportData(), exported)
    }

    @MainActor func testInterleavedWorkoutExportsInCompletionOrderAfterCorrection() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: Entry.self, WorkoutDraft.self, configurations: config))
        let workouts = WorkoutStore(context: context), draft = try workouts.start()
        let first = WorkoutSet(exerciseID: "benchPress", reps: 8, weightGrams: 35_000)
        let row = WorkoutSet(exerciseID: "row", reps: 10, weightGrams: nil)
        let last = WorkoutSet(exerciseID: "benchPress", reps: 6, weightGrams: 37_500)
        for set in [first, row, first] { try workouts.append(set, to: draft) }
        try workouts.replaceSet(at: 2, with: last, in: draft)
        _ = try workouts.finish(draft)
        let exported = try DiaryStore(context: context).exportData()
        let target = try store()
        XCTAssertEqual(try target.importData(exported).inserted, 1)
        let entry = try XCTUnwrap(target.context.fetch(FetchDescriptor<Entry>()).first)
        XCTAssertEqual(entry.note, "")
        XCTAssertEqual(entry.previewText, "卧推等 2 个动作 · 3 组")
        XCTAssertEqual(try WorkoutLog.decode(XCTUnwrap(entry.workoutData)).sets, [first, row, last])
    }

    @MainActor func testNoDetailsExportsV1EvenAfterReadingV2() throws {
        let db = try store()
        XCTAssertEqual(try object(db.exportData())["schemaVersion"] as? Int, 1)
        XCTAssertEqual(try db.importData(file(2, row(first))).inserted, 1)
        let json = try object(db.exportData())
        XCTAssertEqual(json["schemaVersion"] as? Int, 1)
        let entries = try XCTUnwrap(json["entries"] as? [[String: Any]])
        XCTAssertFalse(try XCTUnwrap(entries.first).keys.contains("workout"))
        for value in ["null", sets(push)] {
            XCTAssertThrowsError(try db.importData(file(1, row(second, workout: value))))
        }
    }

    @MainActor func testMalformedWorkoutRejectsWholeBatch() throws {
        let db = try store()
        let before = try db.exportData()
        var invalid = ["null", "[]", "{}", #"{"sets":null}"#, #"{"sets":[]}"#,
                       sets("null"), sets("{}"), sets(#"{"exerciseID":3,"reps":10}"#),
                       sets(#"{"exerciseID":"unknown","reps":10}"#),
                       sets(#"{"exerciseID":"pushUp","reps":10,"other":1}"#),
                       #"{"sets":[\#(push)],"other":1}"#,
                       "{\"sets\":[" + Array(repeating: push, count: 1001).joined(separator: ",") + "]}"]
        for bad in ["true", "false", "null", "1.0", "1e0", "\"1\"", "0", "-1", "1000"] {
            invalid.append(sets(#"{"exerciseID":"pushUp","reps":\#(bad)}"#))
        }
        for bad in ["true", "false", "0.0", "1e2", "\"1\"", "-1", "1000001"] {
            invalid.append(sets(#"{"exerciseID":"pushUp","reps":1,"weightGrams":\#(bad)}"#))
        }
        for (index, detail) in invalid.enumerated() {
            XCTAssertThrowsError(try db.importData(file(2, row(first), row(second, workout: detail))), "case \(index)")
            XCTAssertEqual(try db.exportData(), before)
            XCTAssertFalse(db.context.hasChanges)
        }
        XCTAssertThrowsError(try db.importData(file(2, row(second, category: "family", workout: sets(push)))))
        XCTAssertEqual(try db.exportData(), before)
    }

    @MainActor func testChangedOrderMissingDetailOrChangedWeightConflictsAtomically() throws {
        let db = try store()
        _ = try db.importData(file(2, row(first, workout: sets(bench, push))))
        let before = try db.exportData()
        for different in [row(first, workout: sets(push, bench)), row(first),
                          row(first, workout: sets(bench, #"{"exerciseID":"pushUp","reps":10,"weightGrams":0}"#))] {
            XCTAssertThrowsError(try db.importData(file(2, row(second), different)))
            XCTAssertEqual(try db.exportData(), before)
            XCTAssertFalse(db.context.hasChanges)
        }
    }

    @MainActor func testLegacyNoteMatchingSummarySurvivesCorrectionAndRoundTrip() throws {
        let db = try store()
        let legacy = row(first, workout: sets(bench)).replacingOccurrences(
            of: #""note":"""#, with: #""note":"卧推 · 1 组""#)
        _ = try db.importData(file(2, legacy))
        let entry = try XCTUnwrap(db.context.fetch(FetchDescriptor<Entry>()).first)
        XCTAssertEqual(entry.previewText, "卧推 · 1 组")
        let corrected = WorkoutSet(exerciseID: "row", reps: 9, weightGrams: nil)
        try WorkoutStore(context: db.context).replaceSet(at: 0, with: corrected, in: entry)
        let target = try store()
        _ = try target.importData(db.exportData())
        let restored = try XCTUnwrap(target.context.fetch(FetchDescriptor<Entry>()).first)
        XCTAssertEqual(restored.note, "卧推 · 1 组")
        XCTAssertEqual(restored.previewText, "划船 · 1 组\n备注：卧推 · 1 组")
    }

    @MainActor func testCategoryGuardAndCorruptLocalDetail() throws {
        let db = try store()
        _ = try db.importData(file(2, row(first, workout: sets(push))))
        let entry = try XCTUnwrap(db.context.fetch(FetchDescriptor<Entry>()).first)
        let before = try db.exportData()
        XCTAssertThrowsError(try db.save(existing: entry, category: .family, occurredAt: entry.occurredAt,
                                          timeZoneID: "UTC", note: "不应保存", durationMinutes: nil))
        XCTAssertEqual(try db.exportData(), before)
        XCTAssertFalse(db.context.hasChanges)
        let detail = entry.workoutData
        _ = try db.save(existing: entry, category: .exercise, occurredAt: entry.occurredAt,
                        timeZoneID: "UTC", note: "新备注", durationMinutes: 20)
        XCTAssertEqual(entry.workoutData, detail)
        entry.workoutData = Data("null".utf8)
        try db.context.save()
        XCTAssertEqual(entry.requiredCategory, .exercise)
        XCTAssertThrowsError(try entry.workoutLog())
        XCTAssertThrowsError(try db.save(existing: entry, category: .reading, occurredAt: entry.occurredAt,
                                         timeZoneID: "UTC", note: "不应保存", durationMinutes: nil))
        XCTAssertThrowsError(try db.exportData())
    }
}
