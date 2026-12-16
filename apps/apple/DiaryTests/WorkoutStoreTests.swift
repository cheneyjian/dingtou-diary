import Foundation
import SwiftData
import XCTest
@testable import Diary

final class WorkoutStoreTests: XCTestCase {
    private let bench = WorkoutSet(exerciseID: "benchPress", reps: 8, weightGrams: 62_500)
    private let pull = WorkoutSet(exerciseID: "pullUp", reps: 6, weightGrams: nil)

    @MainActor private func makeStore() throws -> WorkoutStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return WorkoutStore(context: ModelContext(try ModelContainer(for: Entry.self, WorkoutDraft.self, configurations: config)))
    }

    func testCodecRoundTripKeepsOrderRepeatedSetsAndOptionalWeight() throws {
        let boundary = WorkoutSet(exerciseID: "squat", reps: 999, weightGrams: 1_000_000)
        let zero = WorkoutSet(exerciseID: "pushUp", reps: 1, weightGrams: 0)
        let log = WorkoutLog(sets: [bench, pull, bench, boundary, zero])
        XCTAssertEqual(try WorkoutLog.decode(log.validatedData()), log)
        XCTAssertEqual(WorkoutExercise.benchPress.rawValue, "benchPress")
        XCTAssertTrue(WorkoutExercise.allCases.allSatisfy { !$0.title.isEmpty && $0.id == $0.rawValue })
    }

    @MainActor func testExerciseGroupsKeepOriginalIndicesThroughCorrectionsAndDeletion() throws {
        let store = try makeStore(), draft = try store.start()
        XCTAssertEqual(try draft.log().groups(selecting: .row).map(\.indices), [[]])
        for set in [bench, pull, bench] { try store.append(set, to: draft) }
        let groups = try draft.log().groups(selecting: .row)
        XCTAssertEqual(groups.map(\.exercise), [.benchPress, .pullUp, .row])
        XCTAssertEqual(groups.map(\.indices), [[0, 2], [1], []])
        let index = groups[0].indices[1]
        let corrected = WorkoutSet(exerciseID: "benchPress", reps: 9, weightGrams: 65_000)
        try store.replaceSet(at: index, with: corrected, in: draft)
        XCTAssertThrowsError(try store.replaceSet(at: 3, with: pull, in: draft))
        XCTAssertThrowsError(try store.replaceSet(at: 1, with: .init(exerciseID: "row", reps: 0, weightGrams: nil), in: draft))
        let fresh = WorkoutStore(context: ModelContext(store.context.container))
        XCTAssertEqual(try fresh.start().log().sets, [bench, pull, corrected])
        try store.replaceSet(at: index, with: pull, in: draft)
        XCTAssertEqual(try draft.log().groups(selecting: .pullUp).map(\.indices), [[0], [1, 2]])
        try store.removeSet(at: index, from: draft)
        XCTAssertEqual(try draft.log().sets, [bench, pull])
        try store.removeSet(at: 0, from: draft)
        XCTAssertEqual(try draft.log().groups(selecting: .pullUp).map(\.indices), [[0]])
    }

    func testEncodingAndDecodingEnforceSameDomain() throws {
        let badLogs = [
            WorkoutLog(sets: []), WorkoutLog(sets: Array(repeating: bench, count: WorkoutLog.maxSets + 1)),
            WorkoutLog(sets: [.init(exerciseID: "not-in-catalog", reps: 1, weightGrams: nil)]),
            WorkoutLog(sets: [.init(exerciseID: "benchPress", reps: 0, weightGrams: nil)]),
            WorkoutLog(sets: [.init(exerciseID: "benchPress", reps: 1000, weightGrams: nil)]),
            WorkoutLog(sets: [.init(exerciseID: "squat", reps: 8, weightGrams: -1)]),
            WorkoutLog(sets: [.init(exerciseID: "squat", reps: 8, weightGrams: 1_000_001)])
        ]
        for log in badLogs {
            let unchecked = try JSONEncoder().encode(log)
            XCTAssertThrowsError(try log.validatedData())
            XCTAssertThrowsError(try WorkoutLog.decode(unchecked))
        }
        XCTAssertThrowsError(try WorkoutLog.decode(Data("{}".utf8)))
    }

    @MainActor func testRelaunchResumesThenFinishesExactlyOneEntry() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = ModelConfiguration(url: directory.appendingPathComponent("diary.store"), cloudKitDatabase: .none)
        func reopen() throws -> WorkoutStore {
            let container = try ModelContainer(for: Entry.self, WorkoutDraft.self, configurations: config)
            return WorkoutStore(context: ModelContext(container))
        }

        let id: String, startedAt: Date, zone: String
        do {
            let store = try reopen()
            let draft = try store.start()
            id = draft.workoutID; startedAt = draft.startedAt; zone = draft.timeZoneID
            XCTAssertEqual(try store.start().workoutID, id)
            try store.append(bench, to: draft)
            try store.append(pull, to: draft)
            XCTAssertEqual(try store.context.fetchCount(FetchDescriptor<WorkoutDraft>()), 1)
            XCTAssertEqual(try store.context.fetchCount(FetchDescriptor<Entry>()), 0)
        }
        do {
            let store = try reopen()
            let resumed = try store.start()
            XCTAssertEqual(resumed.workoutID, id)
            XCTAssertEqual(try resumed.log().sets, [bench, pull])
            let first = try store.finish(resumed)
            XCTAssertEqual(first.id, id)
            XCTAssertEqual(first.occurredAt, startedAt)
            XCTAssertEqual(first.timeZoneID, zone)
            XCTAssertEqual(first.categoryRaw, Category.exercise.rawValue)
            XCTAssertEqual(try WorkoutLog.decode(XCTUnwrap(first.workoutData)).sets, [bench, pull])
            let next = try store.start()
            XCTAssertNotEqual(next.workoutID, id)
            XCTAssertEqual(try WorkoutStore(context: store.context).finish(resumed).id, id)
            XCTAssertThrowsError(try store.append(bench, to: resumed))
            XCTAssertThrowsError(try store.discard(resumed))
            XCTAssertEqual(try next.log().sets, [])
            try store.discard(next)
        }
        let store = try reopen()
        XCTAssertEqual(try store.context.fetch(FetchDescriptor<Entry>()).map(\.id), [id])
        XCTAssertEqual(try store.context.fetchCount(FetchDescriptor<WorkoutDraft>()), 0)
    }

    @MainActor func testDeleteMistypedSetAndDiscardNeverCreateAnEntry() throws {
        let store = try makeStore(), draft = try store.start()
        XCTAssertThrowsError(try store.finish(draft))
        try store.append(bench, to: draft)
        try store.append(pull, to: draft)
        try store.append(bench, to: draft)
        try store.removeSet(at: 1, from: draft)
        XCTAssertThrowsError(try store.removeSet(at: -1, from: draft))
        XCTAssertThrowsError(try store.removeSet(at: 2, from: draft))
        XCTAssertThrowsError(try store.append(.init(exerciseID: "squat", reps: -1, weightGrams: nil), to: draft))
        let fresh = WorkoutStore(context: ModelContext(store.context.container))
        XCTAssertEqual(try fresh.start().log().sets, [bench, bench])
        try store.removeSet(at: 1, from: draft)
        try store.removeSet(at: 0, from: draft)
        XCTAssertEqual(try draft.log().sets, [])
        XCTAssertThrowsError(try store.finish(draft))
        try store.discard(draft)
        XCTAssertThrowsError(try store.finish(draft))
        XCTAssertEqual(try store.context.fetchCount(FetchDescriptor<Entry>()), 0)
        XCTAssertEqual(try store.context.fetchCount(FetchDescriptor<WorkoutDraft>()), 0)
    }

    @MainActor func testFinishRefusesIDCollisionWithoutLosingDraftOrOverwritingEntry() throws {
        let store = try makeStore(), draft = try store.start()
        try store.append(bench, to: draft)
        let other = Entry(id: draft.workoutID, categoryRaw: "reading", occurredAt: draft.startedAt,
                          timeZoneID: draft.timeZoneID, note: "同 ID 的备份记录", durationMinutes: nil,
                          createdAt: draft.startedAt, updatedAt: draft.startedAt)
        store.context.insert(other)
        try store.context.save()
        XCTAssertThrowsError(try store.finish(draft))
        XCTAssertNil(other.workoutData)
        XCTAssertEqual(other.categoryRaw, "reading")
        XCTAssertEqual(try store.start().log().sets, [bench])
        XCTAssertEqual(try store.context.fetchCount(FetchDescriptor<Entry>()), 1)
        XCTAssertFalse(store.context.hasChanges)
    }

    @MainActor func testSuggestionKeepsHistorySeparateFromDraftAndUsesLastMatchingSet() throws {
        let store = try makeStore()
        let older = try store.start()
        try store.append(bench, to: older)
        let oldEntry = try store.finish(older)
        let recent = try store.start()
        let last = WorkoutSet(exerciseID: "benchPress", reps: 5, weightGrams: 70_000)
        for set in [bench, last, pull] { try store.append(set, to: recent) }
        let history = [try store.finish(recent), oldEntry]
        let draft = try store.start()
        let empty = try draft.suggestion(for: .row, newestFirst: history)
        XCTAssertNil(empty.previous)
        XCTAssertEqual(empty.next, WorkoutSet(exerciseID: "row", reps: 8, weightGrams: nil))
        XCTAssertEqual(try draft.suggestion(for: .benchPress, newestFirst: history).next, last)
        let current = WorkoutSet(exerciseID: "benchPress", reps: 12, weightGrams: nil)
        for set in [bench, current, pull] { try store.append(set, to: draft) }
        let suggestion = try draft.suggestion(for: .benchPress, newestFirst: history)
        XCTAssertEqual(suggestion.previous, last)
        XCTAssertEqual(suggestion.next, current)
        try store.removeSet(at: 1, from: draft)
        XCTAssertEqual(try draft.suggestion(for: .benchPress, newestFirst: history).next, bench)
        try store.removeSet(at: 0, from: draft)
        XCTAssertEqual(try draft.suggestion(for: .benchPress, newestFirst: history).next, last)
        XCTAssertEqual(try draft.log().sets, [pull])
    }

    @MainActor func testCompletedSetsRefreshPreviewWithoutWritingNotes() throws {
        let store = try makeStore(), draft = try store.start()
        try store.append(bench, to: draft)
        let entry = try store.finish(draft), id = entry.id
        XCTAssertEqual(entry.note, "")
        XCTAssertEqual(entry.previewText, "卧推 · 1 组")
        try store.replaceSets([pull, bench], in: entry)
        XCTAssertEqual(entry.note, "")
        XCTAssertEqual(entry.previewText, "引体向上等 2 个动作 · 2 组")
        entry.note = "教练提醒：放慢离心"
        entry.updatedAt = .distantPast
        try store.context.save()
        try store.replaceSets([pull], in: entry)
        XCTAssertThrowsError(try store.replaceSets([], in: entry))
        let fresh = ModelContext(store.context.container)
        let saved = try XCTUnwrap(fresh.fetch(FetchDescriptor<Entry>()).first)
        XCTAssertEqual(saved.id, id)
        XCTAssertEqual(saved.note, "教练提醒：放慢离心")
        XCTAssertEqual(saved.previewText, "引体向上 · 1 组\n备注：教练提醒：放慢离心")
        XCTAssertGreaterThan(saved.updatedAt, .distantPast)
        XCTAssertEqual(try WorkoutLog.decode(XCTUnwrap(saved.workoutData)).sets, [pull])
    }

    @MainActor func testCompletedCorrectionChangesOnlyTheSelectedSetAndPreservesPendingEdits() throws {
        let store = try makeStore(), draft = try store.start()
        for set in [bench, pull, bench] { try store.append(set, to: draft) }
        let entry = try store.finish(draft)
        let corrected = WorkoutSet(exerciseID: "row", reps: 9, weightGrams: 42_000)
        let originalPreview = entry.previewText
        try store.replaceSet(at: 2, with: corrected, in: entry)
        XCTAssertNotEqual(entry.previewText, originalPreview)
        XCTAssertEqual(entry.note, "")
        XCTAssertEqual(try entry.workoutLog()?.sets, [bench, pull, corrected])
        let savedData = entry.workoutData
        XCTAssertThrowsError(try store.replaceSet(at: 3, with: bench, in: entry))
        XCTAssertThrowsError(try store.replaceSet(at: 0, with: .init(exerciseID: "row", reps: 0, weightGrams: nil), in: entry))
        let other = WorkoutStore(context: ModelContext(store.context.container))
        XCTAssertThrowsError(try other.replaceSet(at: 1, with: bench, in: entry))
        XCTAssertFalse(store.context.hasChanges)
        entry.note = "尚未保存"
        XCTAssertThrowsError(try store.replaceSet(at: 1, with: bench, in: entry))
        XCTAssertEqual(entry.note, "尚未保存")
        XCTAssertTrue(store.context.hasChanges)
        XCTAssertEqual(entry.workoutData, savedData)
        let saved = try XCTUnwrap(other.context.fetch(FetchDescriptor<Entry>()).first)
        XCTAssertEqual(try saved.workoutLog()?.sets, [bench, pull, corrected])
        XCTAssertNotEqual(saved.note, entry.note)
    }

    @MainActor func testFinishRejectsDirtyContextWithoutSavingOrRollingBackOtherEdits() throws {
        let store = try makeStore(), draft = try store.start()
        try store.append(bench, to: draft)
        let other = Entry(id: UUID().uuidString.lowercased(), categoryRaw: "reading", occurredAt: Date(),
                          timeZoneID: "UTC", note: "未保存", durationMinutes: nil, createdAt: Date(), updatedAt: Date())
        store.context.insert(other)
        XCTAssertThrowsError(try store.finish(draft))
        XCTAssertTrue(store.context.hasChanges)
        XCTAssertTrue(other.modelContext === store.context)
        let fresh = WorkoutStore(context: ModelContext(store.context.container))
        XCTAssertEqual(try fresh.context.fetchCount(FetchDescriptor<Entry>()), 0)
        XCTAssertEqual(try fresh.start().log().sets, [bench])
    }
}
