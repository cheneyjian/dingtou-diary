import Foundation
import SwiftData

enum WorkoutExercise: String, CaseIterable, Identifiable {
    // Raw values are persisted in entries and backups; display titles may change.
    case benchPress, squat, deadlift, overheadPress, row, pullUp, pushUp

    var id: String { rawValue }
    var title: String {
        switch self {
        case .benchPress: return "卧推"
        case .squat: return "深蹲"
        case .deadlift: return "硬拉"
        case .overheadPress: return "肩上推举"
        case .row: return "划船"
        case .pullUp: return "引体向上"
        case .pushUp: return "俯卧撑"
        }
    }
}

struct WorkoutSet: Codable, Equatable {
    static let repsRange = 1...999
    static let weightGramsRange = 0...1_000_000

    let exerciseID: String
    let reps: Int
    let weightGrams: Int?

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(exerciseID, forKey: .exerciseID)
        try values.encode(reps, forKey: .reps)
        try values.encode(weightGrams, forKey: .weightGrams)
    }
}

struct WorkoutLog: Codable, Equatable {
    static let maxSets = 1_000
    var sets: [WorkoutSet]

    struct ExerciseGroup: Identifiable {
        let exercise: WorkoutExercise
        var indices: [Int] = []
        var id: WorkoutExercise { exercise }
    }

    // Group only for display. All mutations still address the chronological sets array.
    func groups(selecting exercise: WorkoutExercise) -> [ExerciseGroup] {
        var groups: [ExerciseGroup] = []
        for (index, set) in sets.enumerated() {
            guard let action = WorkoutExercise(rawValue: set.exerciseID) else { continue }
            if let position = groups.firstIndex(where: { $0.exercise == action }) {
                groups[position].indices.append(index)
            } else {
                groups.append(ExerciseGroup(exercise: action, indices: [index]))
            }
        }
        if !groups.contains(where: { $0.exercise == exercise }) {
            groups.append(ExerciseGroup(exercise: exercise))
        }
        return groups
    }

    private func validate() throws {
        guard (1...Self.maxSets).contains(sets.count) else { throw WorkoutError.invalidCount }
        for set in sets {
            guard WorkoutExercise(rawValue: set.exerciseID) != nil,
                  WorkoutSet.repsRange.contains(set.reps),
                  set.weightGrams.map(WorkoutSet.weightGramsRange.contains) ?? true else {
                throw WorkoutError.invalidSet
            }
        }
    }

    func validatedData() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) throws -> WorkoutLog {
        let log = try JSONDecoder().decode(Self.self, from: data)
        try log.validate()
        return log
    }

    var summary: String {
        let count = Set(sets.map(\.exerciseID)).count
        let title = sets.first.flatMap { WorkoutExercise(rawValue: $0.exerciseID)?.title } ?? "训练"
        return (count > 1 ? "\(title)等 \(count) 个动作" : title) + " · \(sets.count) 组"
    }
}

extension Entry {
    func workoutLog() throws -> WorkoutLog? {
        try workoutData.map(WorkoutLog.decode)
    }
}

private enum WorkoutError: LocalizedError {
    case invalidCount, invalidSet, invalidIndex, inactive, entryConflict

    var errorDescription: String? {
        switch self {
        case .invalidCount: return "每次训练需记录 1 至 \(WorkoutLog.maxSets) 组。"
        case .invalidSet: return "请检查动作、次数和重量。"
        case .invalidIndex: return "找不到这一组。"
        case .inactive: return "这份草稿已结束或不属于当前数据库。"
        case .entryConflict: return "已有记录与本次训练不符，未修改记录。"
        }
    }
}

@Model
final class WorkoutDraft {
    @Attribute(.unique) fileprivate(set) var slot: String
    private(set) var workoutID: String
    private(set) var startedAt: Date
    private(set) var timeZoneID: String
    fileprivate var data: Data?

    // A second tap can arrive with the already-deleted SwiftData instance. Keep
    // its lookup key without dereferencing deleted persistent backing data.
    fileprivate enum Retirement {
        case finished(String), discarded
    }
    @Transient fileprivate var retirement: Retirement?

    fileprivate init(startedAt: Date, timeZoneID: String) {
        slot = "active"
        workoutID = UUID().uuidString.lowercased()
        self.startedAt = startedAt
        self.timeZoneID = timeZoneID
    }

    func log() throws -> WorkoutLog {
        guard retirement == nil else { throw WorkoutError.inactive }
        return try data.map(WorkoutLog.decode) ?? WorkoutLog(sets: [])
    }

    // The reference stays historical even when the draft supplies the next set.
    func suggestion(for exercise: WorkoutExercise, newestFirst history: [Entry]) throws
        -> (previous: WorkoutSet?, next: WorkoutSet) {
        let current = try log().sets.last { $0.exerciseID == exercise.id }
        let previous = history.lazy.compactMap { entry -> WorkoutSet? in
            guard let log = try? entry.workoutLog() else { return nil }
            return log.sets.last { $0.exerciseID == exercise.id }
        }.first
        let next = current ?? previous ?? WorkoutSet(exerciseID: exercise.id, reps: 8, weightGrams: nil)
        return (previous, next)
    }
}

@MainActor
struct WorkoutStore {
    let context: ModelContext

    func start() throws -> WorkoutDraft {
        if let draft = try activeDraft() { return draft }
        let draft = WorkoutDraft(startedAt: try DiaryStore.normalizedDate(Date()), timeZoneID: TimeZone.current.identifier)
        try context.commitDiaryChanges { context.insert(draft) }
        return draft
    }

    func append(_ set: WorkoutSet, to draft: WorkoutDraft) throws {
        try changeSets(in: draft) { $0.append(set) }
    }

    func replaceSet(at index: Int, with set: WorkoutSet, in draft: WorkoutDraft) throws {
        try changeSets(in: draft) { sets in
            guard sets.indices.contains(index) else { throw WorkoutError.invalidIndex }
            sets[index] = set
        }
    }

    func removeSet(at index: Int, from draft: WorkoutDraft) throws {
        try changeSets(in: draft) { sets in
            guard sets.indices.contains(index) else { throw WorkoutError.invalidIndex }
            sets.remove(at: index)
        }
    }

    private func changeSets(in draft: WorkoutDraft, _ change: (inout [WorkoutSet]) throws -> Void) throws {
        try requireActive(draft)
        var log = try draft.log()
        try change(&log.sets)
        let data = log.sets.isEmpty ? nil : try log.validatedData()
        try context.commitDiaryChanges { draft.data = data }
    }

    func finish(_ draft: WorkoutDraft) throws -> Entry {
        if case let .finished(id) = draft.retirement {
            guard let entry = try entry(for: id), entry.categoryRaw == Category.exercise.rawValue,
                  entry.workoutData != nil else { throw WorkoutError.inactive }
            return entry
        }
        try requireActive(draft)
        let id = draft.workoutID
        let log = try draft.log()
        let data = try log.validatedData()
        let result: Entry
        if let existing = try entry(for: id) {
            // Never upsert over a conflicting record (e.g. an imported backup).
            guard existing.categoryRaw == Category.exercise.rawValue,
                  existing.occurredAt == draft.startedAt, existing.timeZoneID == draft.timeZoneID,
                  let payload = existing.workoutData, try WorkoutLog.decode(payload) == log else {
                throw WorkoutError.entryConflict
            }
            result = existing
            try context.commitDiaryChanges { context.delete(draft) }
        } else {
            let now = try DiaryStore.normalizedDate(Date())
            let minutes = max(1, min(Double(Int32.max), now.timeIntervalSince(draft.startedAt) / 60))
            result = Entry(id: id, categoryRaw: Category.exercise.rawValue, occurredAt: draft.startedAt,
                           timeZoneID: draft.timeZoneID, note: "", durationMinutes: Int(minutes),
                           createdAt: now, updatedAt: now)
            result.workoutData = data
            // One save: after relaunch there is either a resumable draft or one entry, never half of each.
            try context.commitDiaryChanges {
                context.insert(result)
                context.delete(draft)
            }
        }
        draft.retirement = .finished(id)
        return result
    }

    func discard(_ draft: WorkoutDraft) throws {
        try requireActive(draft)
        try context.commitDiaryChanges { context.delete(draft) }
        draft.retirement = .discarded
    }

    func replaceSet(at index: Int, with set: WorkoutSet, in entry: Entry) throws {
        try changeSets(in: entry) { sets in
            guard sets.indices.contains(index) else { throw WorkoutError.invalidIndex }
            sets[index] = set
        }
    }

    func replaceSets(_ sets: [WorkoutSet], in entry: Entry) throws {
        try changeSets(in: entry) { $0 = sets }
    }

    private func changeSets(in entry: Entry, _ change: (inout [WorkoutSet]) throws -> Void) throws {
        guard entry.modelContext === context, entry.categoryRaw == Category.exercise.rawValue,
              var log = try entry.workoutLog() else { throw WorkoutError.entryConflict }
        try change(&log.sets)
        let data = try log.validatedData()
        let now = try DiaryStore.normalizedDate(Date())
        try context.commitDiaryChanges {
            entry.workoutData = data
            entry.updatedAt = now
        }
    }

    private func activeDraft() throws -> WorkoutDraft? {
        var query = FetchDescriptor<WorkoutDraft>(predicate: #Predicate { $0.slot == "active" })
        query.fetchLimit = 1
        return try context.fetch(query).first
    }

    private func requireActive(_ draft: WorkoutDraft) throws {
        guard draft.retirement == nil, draft.modelContext === context, try activeDraft() === draft else {
            throw WorkoutError.inactive
        }
    }

    private func entry(for id: String) throws -> Entry? {
        var query = FetchDescriptor<Entry>(predicate: #Predicate { $0.id == id })
        query.fetchLimit = 1
        return try context.fetch(query).first
    }
}
