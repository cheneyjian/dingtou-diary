import Foundation
import SwiftData
import XCTest
@testable import Diary

// Reproduce the pre-reading schema in a separate on-disk store, not the app's container.
private enum BeforeReading {
    @Model final class Entry {
        @Attribute(.unique) var id: String
        var categoryRaw: String
        var occurredAt: Date
        var timeZoneID: String
        var note: String
        var durationMinutes: Int?
        var workoutData: Data? = nil
        var createdAt: Date
        var updatedAt: Date

        init(workout: Data?) {
            id = UUID().uuidString.lowercased()
            categoryRaw = workout == nil ? "reading" : "exercise"
            occurredAt = Date(timeIntervalSince1970: 1234)
            timeZoneID = "UTC"
            note = "升级前的文字"
            workoutData = workout
            createdAt = Date(timeIntervalSince1970: 1234)
            updatedAt = Date(timeIntervalSince1970: 1234)
        }
    }
}

final class ReadingTests: XCTestCase {
    @MainActor func testUpgradePreservesOlderEntriesAndWorkoutDraft() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = ModelConfiguration(url: directory.appendingPathComponent("before.store"), cloudKitDatabase: .none)
        let set = WorkoutSet(exerciseID: "row", reps: 9, weightGrams: nil)
        let data = try WorkoutLog(sets: [set]).validatedData()
        do {
            let old = try ModelContainer(for: BeforeReading.Entry.self, WorkoutDraft.self, configurations: config)
            let context = ModelContext(old)
            context.insert(BeforeReading.Entry(workout: data))
            context.insert(BeforeReading.Entry(workout: nil))
            try context.save()
            let workouts = WorkoutStore(context: context)
            try workouts.append(set, to: workouts.start())
        }
        let migrated = try ModelContainer(for: Entry.self, WorkoutDraft.self, configurations: config)
        let context = ModelContext(migrated)
        let rows = try context.fetch(FetchDescriptor<Entry>())
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows.allSatisfy { $0.readingData == nil && $0.note == "升级前的文字" })
        XCTAssertEqual(rows.compactMap(\.workoutData), [data])
        XCTAssertEqual(try WorkoutStore(context: context).start().log().sets, [set])
        let db = DiaryStore(context: context)
        _ = try record(db, ReadingLog.start(title: "新增"), 50, 22)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Entry>()), 3)
    }

    @MainActor private func store() throws -> DiaryStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return DiaryStore(context: ModelContext(try ModelContainer(for: Entry.self, configurations: config)))
    }

    @MainActor private func record(_ db: DiaryStore, _ book: ReadingLog?, _ time: Int,
                                   _ page: Int?, finished: Bool = false, editing: Entry? = nil) throws -> Entry {
        var log = book
        log?.position = page.map { ReadingPosition(unit: .page, value: String($0)) }
        log?.finished = finished
        return try db.save(existing: editing, category: .reading, occurredAt: Date(timeIntervalSince1970: Double(time)),
                           timeZoneID: "UTC", note: "原文", durationMinutes: nil, reading: log)
    }

    @MainActor func testSameTitlesBackfillAndCorrectionsDeriveIndependentBookmarks() throws {
        let db = try store(), a = try ReadingLog.start(title: "同名"), b = try ReadingLog.start(title: "同名")
        func books() throws -> [ReadingBook] { ReadingBook.library(try db.context.fetch(FetchDescriptor<Entry>())) }
        _ = try record(db, nil, 90, nil)
        _ = try record(db, a, 1, 86)
        _ = try record(db, b, 2, 5)
        _ = try record(db, a, 4, 104)
        _ = try record(db, a, 3, 92)
        let latest = try record(db, a, 5, nil)
        XCTAssertEqual(try books().map(\.id), [a.bookID, b.bookID])
        XCTAssertEqual(try books().map { $0.current.bookmark?.value }, ["104", "5"])
        XCTAssertEqual(latest.note, "原文")
        XCTAssertEqual(latest.requiredCategory, .reading)
        XCTAssertThrowsError(try db.save(existing: latest, category: .exercise, occurredAt: Date(), timeZoneID: "UTC", note: "", durationMinutes: nil))
        let back = try record(db, a, 6, 80, finished: true)
        XCTAssertEqual(try books().first?.current.bookmark?.value, "80")
        XCTAssertTrue(try XCTUnwrap(books().first).current.finished)
        _ = try record(db, b, 6, 81, editing: back)
        XCTAssertEqual(try books().map { $0.current.bookmark?.value }, ["81", "104"])
        try db.remove(back)
        XCTAssertEqual(try books().map { $0.current.bookmark?.value }, ["104", "5"])
        XCTAssertEqual(try db.context.fetchCount(FetchDescriptor<Entry>()), 6)
    }

    @MainActor func testTiesRereadingAndDeletingLastRound() throws {
        let db = try store(), log = try ReadingLog.start(title: "A")
        let a = try record(db, log, 5, 20), b = try record(db, log, 5, 30, finished: true)
        a.createdAt = b.createdAt.addingTimeInterval(1)
        XCTAssertEqual(ReadingBook.library([b, a]).first?.current.bookmark?.value, "20")
        a.createdAt = b.createdAt
        try db.context.save()
        let expected = a.id < b.id ? "20" : "30"
        XCTAssertEqual(ReadingBook.library([b, a]).first?.current.bookmark?.value, expected)
        let old = try XCTUnwrap(ReadingBook.library([a, b]).first)
        let next = try ReadingInput(book: old).record()
        XCTAssertNotEqual(next.roundID, log.roundID)
        XCTAssertEqual(next.bookID, log.bookID)
        let c = try record(db, next, 1, nil)
        let book = try XCTUnwrap(ReadingBook.library([a, b, c]).first)
        XCTAssertEqual(book.rounds.count, 2)
        XCTAssertNil(book.current.bookmark)
        XCTAssertFalse(book.current.finished)
        try db.remove(c)
        let rows = try db.context.fetch(FetchDescriptor<Entry>())
        XCTAssertTrue(try XCTUnwrap(ReadingBook.library(rows).first).current.finished)
        try db.remove(b)
        XCTAssertFalse(try XCTUnwrap(ReadingBook.library([a]).first).current.finished)
    }

    @MainActor func testQuickNoteRemainsIndependentAndContinuationDoesNotCopyPosition() throws {
        let db = try store(), book = try ReadingLog.start(title: "书")
        let quick = try record(db, nil, 9, nil)
        XCTAssertNil(quick.requiredCategory)
        XCTAssertEqual(quick.previewText, "原文")
        var detail = book
        detail.position = .init(unit: .chapter, value: "尾声")
        let linked = try db.save(existing: nil, category: .reading, occurredAt: Date(), timeZoneID: "UTC",
                                 note: "", durationMinutes: nil, reading: detail)
        let library = ReadingBook.library([quick, linked])
        let current = try XCTUnwrap(library.first)
        let input = ReadingInput(book: current)
        XCTAssertEqual(input.unit, .chapter)
        XCTAssertTrue(input.value.isEmpty)
        XCTAssertNil(try input.record().position)
        XCTAssertEqual(current.current.items.count, 1)
        try db.remove(linked)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: db.exportData()) as? [String: Any])
        XCTAssertEqual(object["schemaVersion"] as? Int, 1)
        XCTAssertTrue(ReadingBook.library(try db.context.fetch(FetchDescriptor<Entry>())).isEmpty)
    }

    @MainActor func testSwitchingUnitsAndChangingBookKeepIndependentDraftValues() throws {
        let db = try store(), log = try ReadingLog.start(title: "Dune")
        let books = ReadingBook.library([try record(db, log, 1, 30)])
        var input = ReadingInput()
        input.title = " dune "
        XCTAssertTrue(input.needsChoice(in: books))
        input.confirmNew()
        XCTAssertFalse(input.needsChoice(in: books))
        XCTAssertNotEqual(try input.record().bookID, log.bookID)
        input.title = "Dune"
        XCTAssertTrue(input.needsChoice(in: books))
        input.value = "86"
        input.unit = .percent
        XCTAssertNil(try input.record().position)
        input.value = "27"
        input.unit = .chapter
        XCTAssertTrue(input.value.isEmpty)
        input.value = "尾声"
        input.select(try XCTUnwrap(books.first))
        XCTAssertEqual(try input.record().bookID, log.bookID)
        XCTAssertEqual(try input.record().position?.unit, .chapter)
        input.chooseAgain()
        XCTAssertNil(input.bookmark)
        input.title = "另一部"
        input.unit = .page
        XCTAssertEqual(try input.record().position?.value, "86")
        input.unit = .percent
        XCTAssertEqual(try input.record().position?.value, "27")
        input.unit = .chapter
        XCTAssertEqual(try input.record().position?.value, "尾声")
    }

    @MainActor func testPositionsAndAtomicRejection() throws {
        let db = try store(), book = try ReadingLog.start(title: "A")
        let entry = try record(db, book, 1, 4)
        let before = try db.exportData()
        for page in [0, -1, Int(Int32.max) + 1] {
            XCTAssertThrowsError(try record(db, book, 2, page, editing: entry))
        }
        XCTAssertEqual(try db.exportData(), before)
        for position in [ReadingPosition(unit: .chapter, value: "尾声"), .init(unit: .percent, value: "0"), .init(unit: .page, value: "1")] {
            var log = book; log.position = position
            XCTAssertEqual(try ReadingLog.decode(log.validatedData()), log)
        }
        var row = book.json
        row["finished"] = 1
        XCTAssertThrowsError(try ReadingLog.parse(row))
        entry.readingData = Data("null".utf8)
        try db.context.save()
        XCTAssertThrowsError(try db.exportData())
        XCTAssertEqual(entry.requiredCategory, .reading)
    }
}
