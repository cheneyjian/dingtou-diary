import Foundation

extension Review {
    struct Reflection: Identifiable {
        enum Topic: String { case rhythm, reading, bookmark, workout, memory }
        struct Source: Identifiable {
            let entry: Entry
            let detail: String
            var id: String { entry.id }
        }
        let topic: Topic
        let title: String
        let question: String
        let sources: [Source]
        var id: String { topic.rawValue }
    }

    // Entries arrive in timeline order, newest civil day first. Keep endpoints, not a copy of the diary.
    struct Reflections {
        private struct Pair {
            let newest: Reflection.Source
            let day: Date
            var oldest: Reflection.Source?
            var days = Set<Date>()

            mutating func add(_ source: Reflection.Source, on date: Date) {
                days.insert(date)
                if date != day { oldest = source }
            }
            var sources: [Reflection.Source] { [oldest, newest].compactMap { $0 } }
        }

        private struct Book {
            let title: String
            let round: String
            let latest: Reflection.Source
            let day: Date
            var finished = false
            var notes: Pair?
            var positions: Pair?

            mutating func include(_ source: Reflection.Source, on date: Date, log: ReadingLog, hasNote: Bool) {
                if log.finished { finished = true }
                if hasNote {
                    if notes == nil { notes = Pair(newest: source, day: date) }
                    notes?.add(source, on: date)
                } else if log.position != nil {
                    if positions == nil { positions = Pair(newest: source, day: date) }
                    positions?.add(source, on: date)
                }
            }

            func reflection(cutoff: Date) -> Reflection? {
                if let notes {
                    if notes.oldest != nil {
                        return Reflection(topic: .reading, title: "再看《\(title)》的两段感想",
                                          question: "把这两段话放在一起看，哪些想法你现在仍然认同？有没有想改写的地方？",
                                          sources: notes.sources)
                    }
                    return Reflection(topic: .reading, title: "重读《\(title)》的笔记",
                                      question: "今天再读这段话，你想给当时的自己补充些什么？", sources: [notes.newest])
                }
                let paused = !finished && day <= cutoff
                if let positions, positions.oldest != nil {
                    let prompt = paused ? "最近 14 天没有这本书的新记录。上次读到的内容里，有没有一句话值得留下？"
                                        : "读到这里，有没有一句话值得留下？"
                    return Reflection(topic: .reading, title: "《\(title)》的两次书签", question: prompt, sources: positions.sources)
                }
                if paused {
                    return Reflection(topic: .bookmark, title: "《\(title)》最近 14 天没有新记录",
                                      question: "现在还想接着读吗？也可以把它留到以后。", sources: [latest])
                }
                return nil
            }
        }

        private var books: [String: Book] = [:]
        private var exercises: [WorkoutExercise: Pair] = [:]
        private var weeks: [Category: Set<Date>] = [:]
        private var latest: [Category: Reflection.Source] = [:]
        private var memories: [Category: Reflection.Source] = [:]

        mutating func include(_ entry: Entry, day: Date, week: Date, reading: ReadingLog?, workout: WorkoutLog?) {
            guard let category = Category(rawValue: entry.categoryRaw) else { return }
            let note = entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
            weeks[category, default: []].insert(week)
            if latest[category] == nil {
                latest[category] = Reflection.Source(entry: entry, detail: "最近一次\(category.title)记录")
            }
            if let log = reading {
                let detail = [log.position?.label, note.isEmpty ? nil : note].compactMap { $0 }.joined(separator: " · ")
                let excerpt = Reflection.Source(entry: entry, detail: detail.isEmpty ? "记录了阅读" : detail)
                if books[log.bookID] == nil {
                    books[log.bookID] = Book(title: log.title, round: log.roundID, latest: excerpt, day: day)
                }
                guard books[log.bookID]?.round == log.roundID else { return }
                books[log.bookID]?.include(excerpt, on: day, log: log, hasNote: !note.isEmpty)
            } else if let log = workout {
                var counts: [WorkoutExercise: Int] = [:]
                var first: [WorkoutExercise: WorkoutSet] = [:]
                for set in log.sets {
                    guard let exercise = WorkoutExercise(rawValue: set.exerciseID) else { continue }
                    counts[exercise, default: 0] += 1
                    if first[exercise] == nil { first[exercise] = set }
                }
                for (exercise, set) in first {
                    let load = set.weightGrams.map { "\((Double($0) / 1000).formatted(.number.grouping(.never))) kg" } ?? "未填重量"
                    let text = "共 \(counts[exercise, default: 0]) 组，首组 \(load) × \(set.reps) 次"
                    let sample = Reflection.Source(entry: entry, detail: text)
                    exercises[exercise, default: Pair(newest: sample, day: day)].add(sample, on: day)
                }
                // Older clients stored a generated summary as a note. Don't present it as a personal thought.
                if !note.isEmpty && note != log.summary { memories[category] = Reflection.Source(entry: entry, detail: note) }
            } else if !note.isEmpty {
                memories[category] = Reflection.Source(entry: entry, detail: note)
            }
        }

        func make(through today: Date) -> [Reflection] {
            var result: [Reflection] = []
            let cutoff = Review.calendar(Review.utc).date(byAdding: .day, value: -14, to: today)!
            let recent = books.values.sorted { a, b in
                a.day == b.day ? a.latest.id < b.latest.id : a.day > b.day
            }
            // One reading prompt at most. A newer bookmark must not displace a pair of notes.
            let annotated = recent.first { $0.notes?.oldest != nil } ?? recent.first { $0.notes != nil }
            if let reading = annotated?.reflection(cutoff: cutoff) { result.append(reading) }
            let actions = WorkoutExercise.allCases.filter { exercises[$0]?.oldest != nil }
            if let action = actions.max(by: { (exercises[$0]?.days.count ?? 0) < (exercises[$1]?.days.count ?? 0) }),
               let pair = exercises[action] {
                result.append(Reflection(topic: .workout, title: "\(action.title) · 两次训练的首组",
                                         question: "这两次做动作时，身体的感受和休息节奏有没有不同？", sources: pair.sources))
            }
            var covered = Set(result.compactMap { $0.sources.first?.entry.categoryRaw })
            for category in [Category.family, .friends, .investment, .reading, .exercise] {
                guard !covered.contains(category.rawValue), let source = memories[category] else { continue }
                result.append(Reflection(topic: .memory, title: "重读一段「\(category.title)」",
                                         question: category.memoryQuestion, sources: [source]))
                covered.insert(category.rawValue)
                break
            }
            if !covered.contains(Category.reading.rawValue) {
                let book = recent.first { $0.positions?.oldest != nil } ?? recent.last { !$0.finished && $0.day <= cutoff }
                if let reading = book?.reflection(cutoff: cutoff) {
                    result.append(reading)
                    covered.insert(Category.reading.rawValue)
                }
            }
            let categories = Category.allCases.sorted { (weeks[$0]?.count ?? 0) > (weeks[$1]?.count ?? 0) }
            for category in categories {
                guard !covered.contains(category.rawValue), let count = weeks[category]?.count, count >= 3,
                      let source = latest[category] else { continue }
                result.append(Reflection(topic: .rhythm, title: "有 \(count) 个自然周记下了「\(category.title)」",
                                         question: category.rhythmQuestion, sources: [source]))
                break
            }
            return result
        }
    }
}

private extension Category {
    var memoryQuestion: String {
        switch self {
        case .family: "几年后再读到这里，你最想记得那天的哪个细节？"
        case .friends: "那件事后来怎么样了？还有什么想问问对方的？"
        case .investment: "回想当时的判断，哪些依据现在还值得核实？"
        case .reading: "今天再读这段话，你会怎么理解？"
        case .exercise: "那天身体感觉怎么样？下次有什么想保留或调整的？"
        }
    }
    var rhythmQuestion: String {
        switch self {
        case .family: "这些日子里，有没有一次相处让你特别想记下来？"
        case .friends: "这几次帮忙之后，有没有一件事你还想跟进？"
        case .investment: "这几次做判断前，你通常会先看哪些信息？"
        case .reading: "通常在什么时间或场合，你更容易开始阅读？"
        case .exercise: "这几周里，哪种安排更适合你去运动？"
        }
    }
}
