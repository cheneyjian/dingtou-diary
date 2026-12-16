import Foundation
import XCTest
@testable import Diary

final class ReviewTests: XCTestCase {
    #if os(iOS)
    func testInsertionClearsTheStackOnBothSidesBeforeChangingLayers() {
        let halfWidth: CGFloat = 0.35
        for side: CGFloat in [-1, 1] {
            let face = DeckInsertion.center(side: side, outgoing: true)
            let stack = DeckInsertion.center(side: side, outgoing: false)
            let incomingHalfWidth = DeckInsertion.rearScale(depth: 1, reveal: 1) / 2
            XCTAssertGreaterThan((face - stack) * side - halfWidth - incomingHalfWidth, 0.03)
            let phoneEdge: CGFloat = 0.5 / 0.65
            XCTAssertGreaterThan(abs(face) + halfWidth, phoneEdge) // Outer edge can leave the phone.
            XCTAssertLessThan(abs(face) - halfWidth, phoneEdge) // The card never disappears.
        }
    }

    func testSecondCardExposesACornerOnEitherSide() {
        let width: CGFloat = 250, height = width * 1.29
        let scale = DeckInsertion.rearScale(depth: 1, reveal: 0)
        for side: CGFloat in [-1, 1] {
            let p = DeckInsertion.rearOffset(depth: 1, reveal: 0, side: side, width: width)
            XCTAssertGreaterThan(side * p.width + width * scale / 2 - width / 2, 5)
            XCTAssertGreaterThan(-p.height + height * scale / 2 - height / 2, 5)
            XCTAssertEqual(DeckInsertion.rearOffset(depth: 1, reveal: 1, side: side, width: width), .zero)
        }
    }

    func testIncomingFaceKeepsRoomToGrowAfterHandoff() {
        let scales = (0...10).map { DeckInsertion.rearScale(depth: 1, reveal: CGFloat($0) / 10) }
        XCTAssertTrue(zip(scales, scales.dropFirst()).allSatisfy { $0 < $1 })
        XCTAssertEqual(scales.first!, 0.78, accuracy: 0.001)
        XCTAssertEqual(scales.last!, 0.90, accuracy: 0.001)
    }

    func testDeckUsesFinalDisplacementAndVelocityOnLift() {
        func turn(_ x: CGFloat, _ y: CGFloat = 0, _ vx: CGFloat = 0) -> Bool {
            DeckStroke.shouldTurnOnLift(CGSize(width: x, height: y), width: 200, velocity: vx)
        }
        XCTAssertFalse(turn(4)) // Returned near the starting point before lift.
        XCTAssertTrue(turn(-61))
        XCTAssertTrue(turn(18, 0, 650))
        XCTAssertFalse(turn(18, 0, -650))
        XCTAssertFalse(turn(80, 110))
    }
    #endif

    private func event(_ id: String, _ category: Diary.Category, _ stamp: String,
                       zone: String = "UTC", minutes: Int? = nil) throws -> Entry {
        let instant = try XCTUnwrap(ISO8601DateFormatter().date(from: stamp))
        return Entry(id: id, categoryRaw: category.rawValue, occurredAt: instant, timeZoneID: zone,
                     note: "", durationMinutes: minutes, createdAt: instant, updatedAt: instant)
    }

    func testRollingPeriodsIncludeTodayAndUseLocalDatesAcrossDST() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-04-01T02:00:00Z"))
        let la = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let month = try XCTUnwrap(Review.Scope.month.period(at: now, deviceZone: la))
        let quarter = try XCTUnwrap(Review.Scope.quarter.period(at: now, deviceZone: la))
        let rows = try [event("old", .reading, "2026-01-30T23:59:59Z"),
                        event("prior", .reading, "2026-01-31T00:00:00Z"),
                        event("boundary", .family, "2026-03-01T23:59:59Z"),
                        event("first", .reading, "2026-03-02T00:00:00Z"),
                        event("current", .reading, "2026-04-01T02:00:00Z", zone: la.identifier),
                        event("future", .reading, "2026-04-01T02:00:00Z", zone: "Asia/Tokyo")]
        let report = Review.report(rows, category: nil, period: month)
        XCTAssertEqual(report.groups.flatMap(\.entries).map(\.id), ["current", "first"])
        XCTAssertEqual(report.summary.previousDays, 2)
        XCTAssertEqual(Review.report(rows, category: .reading, period: month).summary.previousDays, 1)
        XCTAssertEqual(quarter.current.lowerBound, try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-01-01T00:00:00Z")))
        XCTAssertEqual(Review.report(rows, category: nil, period: quarter).summary.total.days, 5)
        XCTAssertEqual(Review.report([], category: nil, period: month).summary.previousDays, 0)
    }

    func testMixedSummaryCountsCalendarDaysNotEntriesOrDrafts() throws {
        let stamp = "2026-05-04T02:00:00Z"
        let a = try event("a", .reading, stamp, minutes: 15)
        let b = try event("b", .reading, stamp)
        let c = try event("c", .reading, stamp)
        let book = try ReadingLog.start(title: "同名书")
        a.readingData = try book.validatedData()
        b.readingData = try ReadingLog.start(title: book.title, rereading: book).validatedData()
        c.readingData = try ReadingLog.start(title: book.title).validatedData()
        let exercise = try event("d", .exercise, stamp, minutes: 25)
        let set = WorkoutSet(exerciseID: "row", reps: 6, weightGrams: nil)
        exercise.workoutData = try WorkoutLog(sets: [set, set]).validatedData()
        let plain = try event("e", .exercise, stamp)
        let quick = try event("f", .reading, stamp)
        let entries = [a, b, c, exercise, plain, quick]
        let period = Review.Scope.month.period(at: a.occurredAt, deviceZone: Review.utc)
        let report = Review.report(entries, category: nil, period: period)
        XCTAssertEqual(report.summary.total.days, 1)
        XCTAssertEqual(report.summary.total.entries, 6)
        XCTAssertEqual(report.categories[.reading]?.days, 1)
        XCTAssertEqual(report.categories[.reading]?.entries, 4)
        XCTAssertEqual(report.summary.books.count, 2)
        XCTAssertEqual(report.summary.workouts, 1)
        XCTAssertEqual(report.summary.sets, 2)
        XCTAssertEqual(report.summary.timed, 2)
        XCTAssertEqual(report.summary.minutes, 40)
        let filtered = Review.report(entries, category: .reading, period: period)
        XCTAssertEqual(filtered.summary.minutes, 15)
        XCTAssertEqual(filtered.summary.sets, 0)
        XCTAssertEqual(filtered.groups.flatMap(\.entries).map(\.id), ["a", "b", "c", "f"])
        exercise.workoutData = Data("null".utf8)
        let changed = Review.report([exercise, plain], category: .exercise, period: period)
        XCTAssertEqual(changed.summary.unreadable, 1)
        XCTAssertEqual(changed.summary.workouts, 0)
        XCTAssertEqual(changed.summary.total.entries, 2)
        XCTAssertEqual(Review.report([quick], category: nil, period: period).summary.timed, 0)
    }

    func testReflectionsKeepSourcesWithinSelectedDaysAndCategory() throws {
        let first = try event("a", .family, "2026-04-01T10:00:00Z")
        let middle = try event("b", .family, "2026-04-09T10:00:00Z")
        let last = try event("c", .family, "2026-04-16T10:00:00Z")
        let old = try event("d", .family, "2026-03-15T10:00:00Z")
        let other = try event("e", .friends, "2026-04-11T10:00:00Z")
        old.note = "范围外"; other.note = "朋友"; middle.note = "一起看海"
        let rows = [other, old, middle, last, first]
        let period = Review.Scope.month.period(at: last.occurredAt, deviceZone: Review.utc)
        func reflections() -> [Review.Reflection] { Review.report(rows, category: .family, period: period).reflections }
        XCTAssertEqual(reflections().map(\.topic), [.memory])
        XCTAssertEqual(reflections().first?.sources.map(\.id), ["b"])
        XCTAssertEqual(reflections().first?.sources.first?.detail, "一起看海")
        middle.note = "  \n "
        XCTAssertEqual(reflections().map(\.topic), [.rhythm])
        middle.occurredAt = last.occurredAt
        XCTAssertTrue(reflections().isEmpty)
        XCTAssertTrue(Review.report(rows, category: nil, period: nil).reflections.isEmpty)
        XCTAssertTrue(Review.report(rows, category: nil, period: Review.Scope.thisWeek.period(at: last.occurredAt, deviceZone: Review.utc)).reflections.isEmpty)
    }

    func testNotesOutrankNewerPagesAndAnOlderBooksReminder() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-13T12:00:00Z"))
        let period = Review.Scope.quarter.period(at: now, deviceZone: Review.utc)
        var book = try ReadingLog.start(title: "软件设计的哲学")
        func page(_ day: String, _ value: String, note: String = "") throws -> Entry {
            let entry = try event(day, .reading, "2026-\(day)T12:00:00Z")
            book.position = .init(unit: .page, value: value)
            entry.readingData = try book.validatedData()
            entry.note = note
            return entry
        }
        let early = try page("10-18", "32", note: "我总想把每个函数再拆小一些。")
        let later = try page("11-24", "86", note: "现在更在意接口隐藏了什么。")
        let last = try page("11-26", "104")
        book = try ReadingLog.start(title: "另一本书")
        let pages = try [page("12-05", "5"), page("12-12", "9")]
        let rows = [last, early, later] + pages
        let items = Review.report(rows, category: nil, period: period).reflections
        let comparison = try XCTUnwrap(items.first { $0.topic == .reading })
        XCTAssertEqual(comparison.sources.map(\.id), [early.id, later.id])
        XCTAssertFalse(comparison.question.contains("14 天"))
        XCTAssertFalse(items.contains { $0.topic == .bookmark && $0.title.contains("软件设计的哲学") })
        let plain = try XCTUnwrap(Review.report(pages, category: nil, period: period).reflections.first)
        XCTAssertTrue(plain.question.contains("有没有"))
        XCTAssertFalse(plain.question.contains("新的想法"))
        later.note = "  "
        let single = Review.report([early, later, last], category: nil, period: period).reflections
        XCTAssertEqual(single.first?.sources.map(\.id), [early.id])
        XCTAssertEqual(single.count, 1)
    }

    func testBlankWeeksOfferOnlyOneReferenceAndConcreteMemoriesWin() throws {
        let rows = try ["01", "08", "15"].map { try event($0, .reading, "2026-12-\($0)T08:00:00Z") }
        let period = Review.Scope.month.period(at: rows[2].occurredAt, deviceZone: Review.utc)
        func observations() -> [Review.Reflection] { Review.report(rows, category: nil, period: period).reflections }
        let rhythm = try XCTUnwrap(observations().first)
        XCTAssertEqual(rhythm.topic, .rhythm)
        XCTAssertEqual(rhythm.sources.count, 1)
        XCTAssertTrue(rhythm.question.contains("阅读"))
        var prompts = Set<String>()
        for category in Diary.Category.allCases {
            for entry in rows { entry.categoryRaw = category.rawValue }
            rows[0].note = "一起散步时，爸爸讲起第一次上班的事。"
            let items = observations()
            XCTAssertEqual(items.map(\.topic), [.memory])
            let item = try XCTUnwrap(items.first)
            XCTAssertEqual(item.sources.first?.detail, rows[0].note)
            prompts.insert(item.question)
        }
        XCTAssertEqual(prompts.count, 5)
    }

    func testBookObservationsSeparateRoundsTitlesAndCompletedBooks() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-05-30T12:00:00Z"))
        let period = Review.Scope.month.period(at: now, deviceZone: Review.utc)
        let first = try event("first", .reading, "2026-05-02T12:00:00Z")
        let last = try event("last", .reading, "2026-05-16T12:00:00Z")
        var book = try ReadingLog.start(title: "同名")
        book.position = .init(unit: .page, value: "104")
        first.readingData = try book.validatedData()
        func topics() -> [Review.Reflection] { Review.report([last, first], category: nil, period: period).reflections }
        last.readingData = try ReadingLog.start(title: book.title).validatedData()
        XCTAssertFalse(topics().contains { $0.topic == .reading })
        last.readingData = try ReadingLog.start(title: book.title, rereading: book).validatedData()
        XCTAssertFalse(topics().contains { $0.topic == .reading })
        book.position = .init(unit: .page, value: "86")
        last.readingData = try book.validatedData()
        XCTAssertEqual(topics().first?.sources.map(\.detail), ["第 104 页", "第 86 页"])
        XCTAssertTrue(try XCTUnwrap(topics().first).question.contains("14 天"))
        let ids = topics().flatMap { $0.sources.map(\.id) }
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(Review.report([last], category: nil, period: period).reflections.first?.topic, .bookmark)
        last.occurredAt = now.addingTimeInterval(-13 * 86400)
        XCTAssertFalse(try XCTUnwrap(topics().first).question.contains("14 天"))
        XCTAssertFalse(topics().contains { $0.topic == .bookmark })
        last.occurredAt = now.addingTimeInterval(-16 * 86400)
        book.finished = true
        last.readingData = try book.validatedData()
        XCTAssertFalse(topics().contains { $0.topic == .bookmark })
    }

    func testWorkoutObservationRequiresTwoDaysAndTheSameMovement() throws {
        let a = try event("a", .exercise, "2026-04-01T10:00:00Z")
        let b = try event("b", .exercise, "2026-04-15T10:00:00Z")
        let period = Review.Scope.quarter.period(at: b.occurredAt, deviceZone: Review.utc)
        let row = WorkoutSet(exerciseID: "row", reps: 8, weightGrams: nil)
        let bench = WorkoutSet(exerciseID: "benchPress", reps: 6, weightGrams: 42_000)
        a.workoutData = try WorkoutLog(sets: [row, row]).validatedData()
        b.workoutData = try WorkoutLog(sets: [bench]).validatedData()
        func samples() -> [Review.Reflection.Source]? {
            Review.report([a, b], category: .exercise, period: period).reflections.first { $0.topic == .workout }?.sources
        }
        XCTAssertNil(samples())
        b.workoutData = try WorkoutLog(sets: [bench, .init(exerciseID: "row", reps: 5, weightGrams: 0)]).validatedData()
        XCTAssertEqual(samples()?.map(\.detail), ["共 2 组，首组 未填重量 × 8 次", "共 1 组，首组 0 kg × 5 次"])
        b.occurredAt = a.occurredAt
        XCTAssertNil(samples())
        b.workoutData = Data("null".utf8)
        XCTAssertNil(samples())
    }

    func testMondayBoundaryUsesEventDayNotDeviceZone() throws {
        let instant = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-05-04T02:00:00Z"))
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let la = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let monday = Review.week(of: instant, deviceZone: tokyo)
        let sunday = Review.week(of: instant, deviceZone: la)
        XCTAssertEqual(sunday.upperBound, monday.lowerBound)
        XCTAssertTrue(monday.contains(Review.day(instant, zone: tokyo)))
        XCTAssertFalse(monday.contains(Review.day(instant, zone: la)))
        func event(_ id: String, _ zone: TimeZone, _ category: Diary.Category) -> Entry {
            Entry(id: id, categoryRaw: category.rawValue, occurredAt: instant, timeZoneID: zone.identifier,
                  note: "", durationMinutes: nil, createdAt: instant, updatedAt: instant)
        }
        let events = [event("a", la, .reading), event("b", tokyo, .family), event("c", tokyo, .reading)]
        let days = Review.groups(events, category: nil, week: nil)
        XCTAssertEqual(days.map { $0.entries.map(\.id) }, [["b", "c"], ["a"]])
        XCTAssertEqual(Review.groups(events, category: .reading, week: monday).flatMap(\.entries).map(\.id), ["c"])
    }
}
