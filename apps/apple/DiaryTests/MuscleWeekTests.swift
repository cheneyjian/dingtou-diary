import XCTest
@testable import Diary

final class MuscleWeekTests: XCTestCase {
    func testLoadAndDetailsUseTheSameWorkoutLog() {
        for muscle in MapMuscle.allCases {
            let loads = (22...28).map { day in
                let period = MapPeriod.day(day)
                let load = MuscleWeek.load(muscle, in: period)
                XCTAssertTrue((0...4).contains(load))
                XCTAssertEqual(load == 0, MuscleWeek.rows(muscle, in: period).isEmpty)
                if day == 22 || day == 25 { XCTAssertEqual(load, 0) }
                return load
            }
            XCTAssertEqual(MuscleWeek.load(muscle, in: .week), loads.max())
        }
    }

    func testReferenceDayAndWeeklyDetail() {
        XCTAssertEqual(MuscleWeek.load(.abs, in: .day(26)), 4)
        XCTAssertEqual(MuscleWeek.rows(.abs, in: .day(26)).map(\.name), ["Cable Crunches", "Hanging Leg Raises"])
        XCTAssertEqual(MuscleWeek.rows(.forearms, in: .day(26)).first?.detail, "3 sets of 55 lb × 12")
        XCTAssertEqual(MuscleWeek.suggestions(.sideDelts, in: .week), ["Cable Lateral Raises", "Upright Rows"])
    }
}
