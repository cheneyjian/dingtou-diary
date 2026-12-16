import CoreFoundation
import Foundation

struct ReadingPosition: Codable, Equatable {
    enum Unit: String, Codable, CaseIterable {
        case page, percent, chapter
        var label: String {
            switch self { case .page: "页码"; case .percent: "百分比"; case .chapter: "章节" }
        }
    }
    let unit: Unit
    let value: String
    var label: String {
        switch unit { case .page: "第 \(value) 页"; case .percent: "\(value)%"; case .chapter: value }
    }
    func validate() throws {
        if unit == .chapter {
            guard !value.isEmpty, value == value.trimmingCharacters(in: .whitespacesAndNewlines) else { throw ReadingError.invalid }
        } else {
            let range = unit == .page ? 1...Int(Int32.max) : 0...100
            guard let n = Int(value), String(n) == value, range.contains(n) else { throw ReadingError.position }
        }
    }
}

enum ReadingError: LocalizedError {
    case invalid, position, inconsistent
    var errorDescription: String? {
        switch self {
        case .invalid: "请检查书名和阅读记录。"
        case .position: "页码请填正整数，百分比请填 0 到 100 的整数，也可以留空。"
        case .inconsistent: "同一本书或同一轮阅读的信息不一致，未保存任何更改。"
        }
    }
}

struct ReadingLog: Equatable {
    let bookID: String
    let title: String
    let roundID: String
    let roundStartedAt: Date
    var position: ReadingPosition?
    var finished: Bool

    static func start(title: String, rereading prior: ReadingLog? = nil, now: Date = Date()) throws -> ReadingLog {
        let start = try BackupFormat.milliseconds(now)
        let afterPrior = prior.map { $0.roundStartedAt.addingTimeInterval(0.001) } ?? start
        return ReadingLog(bookID: prior?.bookID ?? UUID().uuidString.lowercased(),
                          title: prior?.title ?? title.trimmingCharacters(in: .whitespacesAndNewlines),
                          roundID: UUID().uuidString.lowercased(),
                          roundStartedAt: try BackupFormat.milliseconds(max(start, afterPrior)),
                          position: nil, finished: false)
    }

    var summary: String {
        var parts = ["《\(title)》"]
        if let position { parts.append(position.label) }
        if finished { parts.append("已读完") }
        return parts.joined(separator: " · ")
    }

    // The same strict representation is used on disk and in backups.
    func validatedData() throws -> Data {
        let data = try JSONSerialization.data(withJSONObject: json, options: .sortedKeys)
        guard try Self.decode(data) == self else { throw ReadingError.invalid }
        return data
    }

    var json: [String: Any] {
        ["bookID": bookID, "title": title, "roundID": roundID,
         "roundStartedAt": BackupFormat.utc.string(from: roundStartedAt), "finished": finished,
         "position": position.map { ["unit": $0.unit.rawValue, "value": $0.value] } as Any? ?? NSNull()]
    }

    static func decode(_ data: Data) throws -> Self {
        try parse(JSONSerialization.jsonObject(with: data))
    }

    static func parse(_ value: Any) throws -> Self {
        guard let row = value as? [String: Any], row.count == 6,
              let book = row["bookID"] as? String, UUID(uuidString: book)?.uuidString.lowercased() == book,
              let round = row["roundID"] as? String, UUID(uuidString: round)?.uuidString.lowercased() == round,
              let title = row["title"] as? String, !title.isEmpty, title == title.trimmingCharacters(in: .whitespacesAndNewlines),
              let flag = row["finished"] as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID(),
              let raw = row["position"] else { throw ReadingError.invalid }
        var position: ReadingPosition?
        if !(raw is NSNull) {
            guard let fields = raw as? [String: String], fields.count == 2,
                  let unit = fields["unit"].flatMap(ReadingPosition.Unit.init(rawValue:)),
                  let text = fields["value"] else { throw ReadingError.invalid }
            position = ReadingPosition(unit: unit, value: text)
            try position?.validate()
        }
        return ReadingLog(bookID: book, title: title, roundID: round,
                          roundStartedAt: try BackupFormat.parseDate(row["roundStartedAt"], field: "roundStartedAt"),
                          position: position, finished: flag.boolValue)
    }

    static func validateLinks(_ logs: [ReadingLog]) throws {
        var books = [String: String](), rounds = [String: ReadingLog]()
        for log in logs {
            if let title = books[log.bookID], title != log.title { throw ReadingError.inconsistent }
            if let prior = rounds[log.roundID], prior.bookID != log.bookID || prior.roundStartedAt != log.roundStartedAt {
                throw ReadingError.inconsistent
            }
            books[log.bookID] = log.title
            rounds[log.roundID] = log
        }
    }
}

extension Entry {
    func readingLog() throws -> ReadingLog? { try readingData.map(ReadingLog.decode) }
}

// A projection, never a second store. Deleting a record also removes its influence on the bookmark.
struct ReadingBook: Identifiable {
    struct Item: Identifiable {
        let entry: Entry
        let log: ReadingLog
        var id: String { entry.id }
    }
    struct Round: Identifiable {
        let latest: Item
        let items: [Item]
        var id: String { latest.log.roundID }
        var bookmark: ReadingPosition? { items.lazy.compactMap(\.log.position).first }
        var finished: Bool { items.contains { $0.log.finished } }
    }
    let current: Round
    let rounds: [Round]
    var id: String { current.latest.log.bookID }
    var title: String { current.latest.log.title }

    static func library(_ records: [Entry]) -> [ReadingBook] {
        let items = records.compactMap { entry -> Item? in
            guard let log = try? entry.readingLog() else { return nil }
            return Item(entry: entry, log: log)
        }
        func newer(_ lhs: Item, _ rhs: Item) -> Bool {
            let a = lhs.entry, b = rhs.entry
            if a.occurredAt != b.occurredAt { return a.occurredAt > b.occurredAt }
            if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
            return a.id < b.id
        }
        return Dictionary(grouping: items, by: \.log.bookID).values.compactMap { book -> ReadingBook? in
            let rounds = Dictionary(grouping: book, by: \.log.roundID).values.compactMap { group -> Round? in
                let sorted = group.sorted(by: newer)
                guard let latest = sorted.first else { return nil }
                return Round(latest: latest, items: sorted)
            }.sorted {
                let a = $0.latest.log, b = $1.latest.log
                return a.roundStartedAt == b.roundStartedAt ? a.roundID < b.roundID : a.roundStartedAt > b.roundStartedAt
            }
            guard let current = rounds.first else { return nil }
            return ReadingBook(current: current, rounds: rounds)
        }.sorted { newer($0.current.latest, $1.current.latest) }
    }
}
