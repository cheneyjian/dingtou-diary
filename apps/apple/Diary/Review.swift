import Foundation

extension Category {
    var title: String {
        switch self { case .reading: "读书"; case .exercise: "健身"; case .investment: "投资"; case .friends: "帮朋友"; case .family: "陪家人" }
    }
    var symbol: String {
        switch self { case .reading: "book"; case .exercise: "figure.walk"; case .investment: "chart.line.uptrend.xyaxis"; case .friends: "hands.sparkles"; case .family: "house" }
    }
    var prompt: String {
        switch self {
        case .reading: "哪句话想留下？"
        case .exercise: "今天做了什么运动？"
        case .investment: "这次投资有什么值得记下？"
        case .friends: "帮上了什么忙？"
        case .family: "一起做了什么？"
        }
    }
}

extension Entry {
    // Presentation only. An old note may match a generated summary, but its origin is unknown.
    var previewText: String {
        if readingData != nil {
            guard let log = try? readingLog() else { return "无法读取阅读明细" }
            return note.isEmpty ? log.summary : "\(log.summary)\n\(note)"
        }
        guard let summary = try? workoutLog()?.summary else { return note }
        if note.isEmpty || note == summary { return summary }
        return "\(summary)\n备注：\(note)"
    }
}

/// Midnight UTC is only an ordering key for a civil date, not the event instant.
enum Review {
    static let utc = TimeZone(secondsFromGMT: 0)!
    static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.firstWeekday = 2
        return calendar
    }
    static func day(_ instant: Date, zone: TimeZone) -> Date {
        let ymd = calendar(zone).dateComponents([.year, .month, .day], from: instant)
        return calendar(utc).date(from: ymd)!
    }
    static func week(of now: Date, deviceZone: TimeZone) -> Range<Date> {
        let today = day(now, zone: deviceZone), cal = calendar(utc)
        let daysSinceMonday = (cal.component(.weekday, from: today) + 5) % 7
        let start = cal.date(byAdding: .day, value: -daysSinceMonday, to: today)!
        return start..<cal.date(byAdding: .day, value: 7, to: start)!
    }
    enum Scope: String, CaseIterable {
        case all = "全部记录", thisWeek = "本周小结", month = "近 30 天", quarter = "近 90 天"

        func period(at now: Date, deviceZone: TimeZone) -> Period? {
            switch self {
            case .all: return nil
            case .thisWeek: return Period(current: Review.week(of: now, deviceZone: deviceZone), previous: nil)
            case .month, .quarter:
                let count = self == .month ? 30 : 90
                let today = Review.day(now, zone: deviceZone)
                let cal = Review.calendar(Review.utc)
                let end = cal.date(byAdding: .day, value: 1, to: today)!
                let start = cal.date(byAdding: .day, value: -count, to: end)!
                let prior = cal.date(byAdding: .day, value: -count, to: start)!
                return Period(current: start..<end, previous: prior..<start)
            }
        }
    }

    struct Period {
        let current: Range<Date>
        let previous: Range<Date>?
        var dates: String {
            let last = Review.calendar(Review.utc).date(byAdding: .day, value: -1, to: current.upperBound)!
            var style = Date.FormatStyle(date: .numeric, time: .omitted)
            style.locale = Locale(identifier: "zh_Hans_CN")
            style.timeZone = Review.utc
            return "\(current.lowerBound.formatted(style)) 至 \(last.formatted(style))"
        }
    }

    struct Count {
        var days = 0
        var entries = 0
    }

    struct Summary {
        var total = Count()
        var timed = 0
        var minutes = 0
        var previousDays = 0
        var books = Set<String>()
        var workouts = 0
        var sets = 0
        var unreadable = 0

        mutating func include(_ entry: Entry, day: Date, week: Date, in reflections: inout Reflections) {
            total.entries += 1
            if let duration = entry.durationMinutes { timed += 1; minutes += duration }
            do {
                let reading = try entry.readingLog()
                let workout = try entry.workoutLog()
                if let reading { books.insert(reading.bookID) }
                if let workout { workouts += 1; sets += workout.sets.count }
                reflections.include(entry, day: day, week: week, reading: reading, workout: workout)
            } catch { unreadable += 1 }
        }
    }

    typealias DayGroup = (day: Date, entries: [Entry])
    struct Report {
        var groups: [DayGroup] = []
        var categories: [Category: Count] = [:]
        var summary = Summary()
        var reflections: [Reflection] = []
    }

    // Use one date key for the timeline and both periods. Category choices always
    // describe the full current period; the summary follows the selected category.
    static func report(_ entries: [Entry], category: Category?, period: Period?) -> Report {
        var result = Report()
        var priorDays = Set<Date>()
        var current = [Date: [Entry]]()
        var categoryDays = [Category: Set<Date>]()
        for entry in entries {
            let matches = category == nil || category?.rawValue == entry.categoryRaw
            if period == nil && !matches { continue }
            let date = day(entry.occurredAt, zone: TimeZone(identifier: entry.timeZoneID) ?? utc)
            if let period {
                guard period.current.contains(date) else {
                    if matches && period.previous?.contains(date) == true { priorDays.insert(date) }
                    continue
                }
                if let key = Category(rawValue: entry.categoryRaw) {
                    result.categories[key, default: Count()].entries += 1
                    categoryDays[key, default: []].insert(date)
                }
            }
            guard matches else { continue }
            current[date, default: []].append(entry)
        }
        for (key, days) in categoryDays { result.categories[key]?.days = days.count }
        result.summary.total.days = current.count
        result.summary.previousDays = priorDays.count
        result.groups = current.keys.sorted(by: >).map { date in
            (date, current[date]!.sorted { lhs, rhs in
                lhs.occurredAt == rhs.occurredAt ? lhs.id < rhs.id : lhs.occurredAt > rhs.occurredAt
            })
        }
        if let period, period.previous != nil {
            var builder = Reflections()
            for group in result.groups {
                let monday = week(of: group.day, deviceZone: utc).lowerBound
                for entry in group.entries {
                    result.summary.include(entry, day: group.day, week: monday, in: &builder)
                }
            }
            let today = calendar(utc).date(byAdding: .day, value: -1, to: period.current.upperBound)!
            result.reflections = builder.make(through: today)
        } else {
            result.summary.total.entries = result.groups.reduce(0) { $0 + $1.entries.count }
        }
        return result
    }

    static func groups(_ entries: [Entry], category: Category?, week: Range<Date>?) -> [DayGroup] {
        report(entries, category: category, period: week.map { Period(current: $0, previous: nil) }).groups
    }
    static func display(_ date: Date, zone: TimeZone, timeOnly: Bool = false) -> String {
        var style = timeOnly ? Date.FormatStyle(date: .omitted, time: .shortened) : Date.FormatStyle(date: .long, time: .omitted).weekday(.wide)
        style.locale = Locale(identifier: "zh_Hans_CN")
        style.timeZone = zone
        return date.formatted(style)
    }
}
