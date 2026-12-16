import Foundation
import SwiftData
import XCTest
@testable import Diary

final class StorageTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let bundle = Bundle(for: StorageTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: "json") ??
            bundle.url(forResource: name, withExtension: "json", subdirectory: "fixtures"),
            "Missing test fixture: \(name).json")
        return try Data(contentsOf: url)
    }

    @MainActor private func makeStore() throws -> DiaryStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: Entry.self, configurations: config)
        return DiaryStore(context: ModelContext(container))
    }

    private func rows(_ data: Data) throws -> [[String: Any]] {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["schemaVersion"] as? Int, 1)
        return try XCTUnwrap(object["entries"] as? [[String: Any]])
    }

    private func backup(_ rows: [[String: Any]]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "entries": rows])
    }

    @MainActor func testValidFixtureRoundTripsAndReimportSkips() throws {
        let store = try makeStore()
        let data = try fixture("valid")
        let first = try store.importData(data)
        XCTAssertEqual(first.inserted, 2)
        XCTAssertEqual(first.skipped, 0)

        let exported = try store.exportData()
        let expected = try rows(data)
        let actual = try rows(exported)
        // JSON object equality, independent of formatting, keys and entry order.
        XCTAssertEqual(Set(expected.map { $0 as NSDictionary }), Set(actual.map { $0 as NSDictionary }))
        let other = try makeStore()
        XCTAssertEqual(try other.importData(exported).inserted, 2)
        XCTAssertEqual(try other.exportData(), exported)
        let again = try store.importData(backup(Array(expected.reversed())))
        XCTAssertEqual(again.inserted, 0)
        XCTAssertEqual(again.skipped, 2)
    }

    @MainActor func testV3MixedRoundTripAndConflictingBookRejectsWholeFile() throws {
        let db = try makeStore(), data = try fixture("v3-mixed-entries")
        XCTAssertEqual(try db.importData(data).inserted, 4)
        let saved = try db.exportData()
        XCTAssertEqual(try JSONSerialization.jsonObject(with: saved) as? NSDictionary,
                       try JSONSerialization.jsonObject(with: data) as? NSDictionary)
        let copy = try makeStore()
        XCTAssertEqual(try copy.importData(saved).inserted, 4)
        XCTAssertEqual(try copy.importData(data).skipped, 4)
        var records = try XCTUnwrap((JSONSerialization.jsonObject(with: data) as? [String: Any])?["entries"] as? [[String: Any]])
        let books = ReadingBook.library(try copy.context.fetch(FetchDescriptor<Entry>()))
        XCTAssertEqual(books.count, 1)
        XCTAssertEqual(books.first?.current.items.count, 2)
        XCTAssertTrue(try XCTUnwrap(books.first).current.finished)
        records[0]["id"] = UUID().uuidString.lowercased()
        records[3]["id"] = UUID().uuidString.lowercased()
        let reading = try XCTUnwrap(records[3]["reading"] as? [String: Any])
        for key in ["title", "bookID", "roundStartedAt"] {
            var changed = reading
            changed[key] = key == "roundStartedAt" ? "2026-01-02T03:04:05.006Z" : UUID().uuidString.lowercased()
            records[3]["reading"] = changed
            let bad = try JSONSerialization.data(withJSONObject: ["schemaVersion": 3, "entries": records])
            XCTAssertThrowsError(try db.importData(bad))
            XCTAssertEqual(try db.exportData(), saved)
            XCTAssertFalse(db.context.hasChanges)
        }
        for version in 1...3 {
            records[0]["reading"] = NSNull()
            let bad = try JSONSerialization.data(withJSONObject: ["schemaVersion": version, "entries": [records[0]]])
            XCTAssertThrowsError(try db.importData(bad))
        }
    }

    @MainActor func testSharedWorkoutFixturesRoundTripWithoutLosingDetails() throws {
        for name in ["v2-valid-workout", "v2-mixed-entries"] {
            let store = try makeStore()
            let data = try fixture(name)
            let expected = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? NSDictionary)
            let count = name == "v2-mixed-entries" ? 2 : 1
            XCTAssertEqual(try store.importData(data).inserted, count)
            let exported = try store.exportData()
            XCTAssertEqual(try JSONSerialization.jsonObject(with: exported) as? NSDictionary, expected, name)
            XCTAssertEqual(try store.importData(exported).skipped, count)
        }
    }

    @MainActor func testDuplicatesCountIndividuallyAndDoNotDeleteMissingRows() throws {
        let store = try makeStore()
        let duplicate = try fixture("duplicate")
        let first = try store.importData(duplicate)
        XCTAssertEqual(first.inserted, 1)
        XCTAssertEqual(first.skipped, 1)
        let merged = try store.importData(fixture("valid"))
        XCTAssertEqual(merged.inserted, 1)
        XCTAssertEqual(merged.skipped, 1)
        let before = try store.exportData()
        let again = try store.importData(duplicate)
        XCTAssertEqual(again.inserted, 0)
        XCTAssertEqual(again.skipped, 2)
        XCTAssertEqual(try store.exportData(), before)
    }

    @MainActor func testInvalidFixturesLeaveExistingStoreUntouched() throws {
        let store = try makeStore()
        _ = try store.save(existing: nil, category: .friends, occurredAt: Date(), timeZoneID: "UTC",
                           note: "已有记录", durationMinutes: nil)
        let before = try store.exportData()
        for name in ["conflict", "invalid-last", "unknown-version", "v1-forbidden-workout",
                     "v1-null-workout", "v2-invalid-workout", "v1-forbidden-reading",
                     "v2-forbidden-reading", "v3-invalid-reading"] {
            let data = try fixture(name)
            XCTAssertThrowsError(try store.importData(data), name)
            XCTAssertEqual(try store.exportData(), before, name)
            XCTAssertFalse(store.context.hasChanges, name)
        }
    }

    @MainActor func testLocalEditConflictsAfterNewRowWithoutOverwritingOrInserting() throws {
        let store = try makeStore()
        _ = try store.importData(fixture("duplicate"))
        let local = try XCTUnwrap(store.context.fetch(FetchDescriptor<Entry>()).first)
        _ = try store.save(existing: local, category: .family, occurredAt: local.occurredAt,
                           timeZoneID: local.timeZoneID, note: "本机编辑", durationMinutes: nil)
        let before = try store.exportData()
        let incoming = try backup(Array(rows(fixture("valid")).reversed()))
        XCTAssertThrowsError(try store.importData(incoming))
        XCTAssertEqual(try store.exportData(), before)
        XCTAssertFalse(store.context.hasChanges)
    }

    @MainActor func testRequiredFieldsTypesAndBounds() throws {
        let store = try makeStore()
        let seed = try XCTUnwrap(rows(fixture("valid")).first)
        for key in seed.keys {
            var missing = seed
            missing.removeValue(forKey: key)
            let data = try backup([missing])
            XCTAssertThrowsError(try store.importData(data), "Missing \(key)")
        }
        let badValues: [(String, Any)] = [
            ("id", "A0000000-0000-4000-8000-000000000001"), ("id", "not-a-uuid"),
            ("category", "travel"), ("timeZoneID", "Mars/Olympus"), ("timeZoneID", "GMT+0830"),
            ("occurredAt", "2025-02-29T12:00:00.000Z"), ("createdAt", "2026-05-01T01:02:03Z"),
            ("updatedAt", "2026-05-01T01:02:03.123+00:00"), ("note", NSNull()),
            ("durationMinutes", 0), ("durationMinutes", -1), ("durationMinutes", 2_147_483_648),
            ("durationMinutes", 1.5), ("durationMinutes", true), ("durationMinutes", "1")
        ]
        for (key, value) in badValues {
            var invalid = seed
            invalid[key] = value
            let data = try backup([invalid])
            XCTAssertThrowsError(try store.importData(data), "\(key): \(value)")
        }
        for version in ["true", "1.0", "\"1\"", "null"] {
            let data = Data("{\"schemaVersion\":\(version),\"entries\":[]}".utf8)
            XCTAssertThrowsError(try store.importData(data))
        }
        let invalidJSON = Data("{\"schemaVersion\":1,\"entries\":[],}".utf8)
        XCTAssertThrowsError(try store.importData(invalidJSON))
        XCTAssertEqual(try store.context.fetchCount(FetchDescriptor<Entry>()), 0)

        var valid = seed
        valid["durationMinutes"] = Int(Int32.max)
        valid["occurredAt"] = "2024-02-29T23:59:59.999Z"
        valid["timeZoneID"] = "Etc/GMT+2"
        valid["note"] = ""
        valid["futureField"] = true
        XCTAssertEqual(try store.importData(backup([valid])).inserted, 1)
    }

    @MainActor func testLocalCreateEditDeleteAndInvalidEdit() throws {
        let store = try makeStore()
        let date = Date(timeIntervalSince1970: 1_770_000_000.123456)
        let entry = try store.save(existing: nil, category: .exercise, occurredAt: date,
                                   timeZoneID: "UTC", note: "", durationMinutes: nil)
        let id = entry.id, created = entry.createdAt
        XCTAssertEqual(id, UUID(uuidString: id)?.uuidString.lowercased())
        XCTAssertEqual(entry.occurredAt.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.001)
        let before = try store.exportData()
        XCTAssertEqual(try store.importData(before).skipped, 1)
        XCTAssertThrowsError(try store.save(existing: entry, category: .family, occurredAt: date,
                                             timeZoneID: "UTC", note: "不应保存", durationMinutes: -1))
        XCTAssertEqual(try store.exportData(), before)
        let edited = try store.save(existing: entry, category: .reading, occurredAt: date,
                                    timeZoneID: "America/New_York", note: "新备注", durationMinutes: 10)
        XCTAssertEqual(edited.id, id)
        XCTAssertEqual(edited.createdAt, created)
        let fresh = ModelContext(store.context.container)
        let persisted = try XCTUnwrap(fresh.fetch(FetchDescriptor<Entry>()).first)
        XCTAssertEqual(persisted.note, "新备注")
        XCTAssertEqual(persisted.categoryRaw, "reading")
        XCTAssertEqual(persisted.timeZoneID, "America/New_York")
        XCTAssertEqual(persisted.durationMinutes, 10)
        try store.remove(edited)
        let reader = ModelContext(store.context.container)
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<Entry>()), 0)
    }
}
