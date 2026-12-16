import XCTest

@MainActor
final class DiaryUITests: XCTestCase {
    private func launchDiary() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-store", UUID().uuidString]
        app.launch()
        return app
    }

    private func press(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "Missing \(element)", file: file, line: line)
        #if os(macOS)
        element.click()
        #else
        element.tap()
        #endif
    }

    private func rows(in app: XCUIApplication, containing text: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'row-' AND label CONTAINS %@", text))
    }

    private func noteField(in app: XCUIApplication) -> XCUIElement {
        // An expanding SwiftUI TextField can expose a text view instead of a text field.
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ AND (elementType == %d OR elementType == %d)",
            "note-field", XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue
        )).firstMatch
    }

    #if os(iOS)
    private func enterWeight(_ value: String, in app: XCUIApplication) {
        // The correction sheet and the session underneath both expose set-weight.
        let fields = app.textFields.matching(identifier: "set-weight")
        XCTAssertTrue(fields.firstMatch.waitForExistence(timeout: 5))
        guard let field = fields.allElementsBoundByIndex.first(where: \.isHittable) else {
            return XCTFail("No accessible weight input")
        }
        // At larger text sizes the accessibility frame includes the label above the input.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.75)).tap()
        field.typeText(value)
        XCTAssertEqual(field.value as? String, value)
    }

    func testWorkoutResumesAfterRelaunchAndFinishesAsOneDiary() {
        let app = launchDiary()
        func openExercise() { press(app.buttons["page-exercise"]); press(app.buttons["deck-exercise"]) }
        openExercise()
        press(app.buttons["workout-start"])
        press(app.buttons["workout-log-set"])
        press(app.buttons["workout-log-set"])
        app.terminate(); app.launch()
        openExercise()
        XCTAssertTrue(app.buttons["workout-start"].label.contains("继续训练"))
        press(app.buttons["workout-start"])
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "2 组")).firstMatch.exists)
        press(app.buttons["workout-finish"])
        let saved = rows(in: app, containing: "健身")
        XCTAssertTrue(saved.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.count, 1)
        XCTAssertTrue(saved.firstMatch.label.contains("卧推 · 2 组"))
        press(saved.firstMatch)
        XCTAssertTrue(app.buttons["workout-saved-set-0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["workout-saved-set-1"].exists)
        XCTAssertTrue(app.staticTexts["卧推 · 2 组"].exists)
        if !app.staticTexts["未填写备注"].exists { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["未填写备注"].exists)
        if !app.buttons["edit-entry"].isHittable { app.swipeUp() }
        press(app.buttons["edit-entry"])
        XCTAssertFalse(app.buttons["category-picker"].isEnabled)
    }

    func testInterleavedWorkoutResumesAndCorrectsTheSecondBenchSet() {
        let app = launchDiary()
        func openWorkout() {
            press(app.buttons["page-exercise"])
            press(app.buttons["deck-exercise"])
            press(app.buttons["workout-start"])
        }
        openWorkout()
        let log = app.buttons["workout-log-set"]
        let bench = app.buttons["workout-group-benchPress"]
        let row = app.buttons["workout-group-row"]
        press(log)
        press(app.buttons["跳过"])
        press(app.buttons["workout-exercise"])
        press(app.buttons["划船"])
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("0 组"))
        press(log)
        press(bench)
        press(log)
        app.terminate(); app.launch()
        openWorkout()
        XCTAssertTrue(bench.waitForExistence(timeout: 5))
        XCTAssertTrue(bench.label.contains("2 组"))
        if !row.exists { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("1 组"))
        let third = app.buttons["workout-draft-set-2"]
        XCTAssertTrue(third.label.contains("第 2 组"))
        press(third)
        XCTAssertTrue(app.navigationBars["修改这一组"].waitForExistence(timeout: 5))
        enterWeight("42", in: app)
        press(app.buttons["保存"])
        XCTAssertTrue(third.waitForExistence(timeout: 5))
        XCTAssertTrue(third.label.contains("42 kg"))
        press(app.buttons["workout-finish"])
        let saved = rows(in: app, containing: "健身")
        XCTAssertTrue(saved.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.count, 1)
        press(saved.firstMatch)
        XCTAssertTrue(app.buttons["workout-saved-set-0"].waitForExistence(timeout: 5))
        for (i, title) in ["卧推", "划船", "卧推"].enumerated() {
            let label = app.buttons["workout-saved-set-\(i)"].label
            XCTAssertTrue(label.contains(title), label)
            XCTAssertEqual(label.contains("42 kg"), i == 2, label)
        }
    }

    func testWorkoutSwitchRestoresInputAndSwipeDeletesOnlyThatSet() {
        let app = launchDiary()
        press(app.buttons["page-exercise"])
        press(app.buttons["deck-exercise"])
        press(app.buttons["workout-start"])
        let weight = app.textFields["set-weight"]
        enterWeight("35", in: app)
        let log = app.buttons["workout-log-set"]
        press(log)
        press(app.buttons["workout-exercise"])
        press(app.buttons["划船"])
        press(log)
        press(app.buttons["workout-group-benchPress"])
        XCTAssertEqual(weight.value as? String, "35")
        press(log)
        let third = app.buttons["workout-draft-set-2"]
        if !third.isHittable { app.swipeUp() }
        XCTAssertTrue(third.label.contains("35 kg"))
        third.swipeLeft()
        press(app.buttons["删除"])
        XCTAssertTrue(third.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["workout-draft-set-0"].label.contains("35 kg"))
        XCTAssertTrue(app.buttons["workout-draft-set-1"].label.contains("自重"))
    }

    func testReflectionOpensOriginalAndDisappearsWhenDeleted() {
        let app = launchDiary()
        press(app.buttons["new-family"])
        let field = noteField(in: app)
        press(field); field.typeText("Walk by the sea")
        press(app.buttons["save-entry"])
        press(app.buttons["close-deck-page"])
        press(app.buttons["home-review"])
        let range = app.buttons["review-range"]
        press(range); press(app.buttons["近 90 天"])
        let toggle = app.buttons["review-reflections"]
        if !toggle.exists || !toggle.isHittable { app.swipeUp() }
        let source = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reflection-memory-'")).firstMatch
        XCTAssertFalse(source.exists)
        XCTAssertEqual(toggle.label, "自我观察")
        XCTAssertEqual(toggle.value as? String, "已收起")
        press(toggle)
        XCTAssertEqual(toggle.value as? String, "已展开")
        if !source.exists || source.frame.maxY > app.frame.height * 0.75 { app.swipeUp() }
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertTrue(source.label.contains("Walk by the sea"))
        let sourceID = source.identifier
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Reflection"; shot.lifetime = .keepAlways; add(shot)
        press(source)
        XCTAssertTrue(app.staticTexts["Walk by the sea"].waitForExistence(timeout: 5))
        press(app.navigationBars["陪家人"].buttons.element(boundBy: 0))
        XCTAssertTrue(app.buttons[sourceID].waitForExistence(timeout: 5))
        if !toggle.exists || !toggle.isHittable { app.swipeDown() }
        XCTAssertEqual(toggle.value as? String, "已展开")
        press(toggle)
        XCTAssertTrue(source.waitForNonExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "已收起")
        press(toggle)
        if !source.exists || !source.isHittable { app.swipeUp() }
        press(app.buttons[sourceID])
        press(app.buttons["删除记录"]); press(app.buttons["确认删除"])
        XCTAssertTrue(app.navigationBars["记录回顾"].waitForExistence(timeout: 5))
        app.swipeDown()
        XCTAssertTrue(app.staticTexts["review-total"].label.contains("0 天，0 条"))
        XCTAssertFalse(toggle.exists)
    }

    func testLongReviewFiltersAndReturnsToTheSameRangeAfterDeletion() {
        let app = launchDiary()
        press(app.buttons["new-reading"])
        press(app.buttons["save-entry"])
        press(app.buttons["close-deck-page"])
        press(app.buttons["home-review"])
        let range = app.buttons["review-range"]
        press(range); press(app.buttons["近 30 天"])
        let total = app.staticTexts["review-total"]
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        XCTAssertTrue(total.label.contains("1 天，1 条"))
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Long review"; shot.lifetime = .keepAlways; add(shot)
        let category = app.buttons["review-category-reading"]
        if !category.isHittable { app.swipeUp() }
        press(category)
        if !total.exists { app.swipeDown() }
        XCTAssertTrue(total.label.contains("读书"))
        let row = rows(in: app, containing: "读书").firstMatch
        if !row.exists || !row.isHittable { app.swipeUp() }
        press(row)
        press(app.buttons["删除记录"])
        press(app.buttons["确认删除"])
        XCTAssertTrue(app.navigationBars["记录回顾"].waitForExistence(timeout: 5))
        app.swipeDown()
        XCTAssertTrue(total.label.contains("读书 · 0 天，0 条"))
        press(app.buttons["review-clear"])
        press(range); press(app.buttons["近 90 天"])
        XCTAssertTrue(total.label.contains("全部类别"))
        press(range); press(app.buttons["本周小结"])
        if !category.exists { app.swipeUp() }
        XCTAssertTrue(category.waitForExistence(timeout: 4))
    }

    func testHomeHeaderOpensBackupActionsAndReview() {
        let app = launchDiary()
        XCTAssertTrue(app.staticTexts["定投日记"].waitForExistence(timeout: 5))
        press(app.buttons["home-more"])
        XCTAssertTrue(app.buttons["导入 JSON 备份"].exists)
        XCTAssertTrue(app.buttons["导出全部记录"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.65)).tap()
        press(app.buttons["home-review"])
        XCTAssertTrue(app.navigationBars["记录回顾"].waitForExistence(timeout: 5))
    }

    func testIllustrationDoesNotDismissOrChangeTheSelectedCategory() {
        let app = launchDiary()
        press(app.buttons["page-investment"])
        press(app.buttons["deck-investment"])
        let close = app.buttons["close-deck-page"]
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        // The static map is decorative and deliberately absent from the accessibility tree.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).tap()
        XCTAssertTrue(close.isHittable, "Tapping the map must not close the category")
        press(close)
        XCTAssertTrue(app.buttons["deck-investment"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["page-investment"].isSelected)
    }

    func testReadingLongTitleAndQuickNoteStayIndependent() {
        let app = launchDiary()
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        press(app.buttons["deck-reading"])
        press(app.buttons["reading-quick"])
        let save = app.buttons["save-entry"]
        press(save)
        XCTAssertTrue(rows(in: app, containing: "读了一会儿").firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["reading-history"].exists)
        press(app.buttons["reading-new"])
        let title = app.textFields["reading-title"]
        press(title); title.typeText("A Philosophy of Software Design Second Edition")
        press(save)
        let resume = app.buttons["reading-continue"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        capture("Reading overview")
        press(resume)
        let position = app.textFields["reading-position"]
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["category-picker"].exists)
        app.typeText("104") // Resume must focus the position without another tap.
        XCTAssertEqual(position.value as? String, "104")
        XCTAssertTrue(save.isHittable)
        XCTAssertTrue(position.isHittable)
        XCTAssertEqual(app.buttons.matching(identifier: "reading-change").count, 1)
        XCTAssertLessThanOrEqual(position.frame.maxY, save.frame.minY - 16)
        capture("Reading input")
        press(save)
        XCTAssertTrue(rows(in: app, containing: "104").firstMatch.waitForExistence(timeout: 5))
        press(app.buttons["reading-history"])
        let items = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reading-item-'"))
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(items.count, 2)
        XCTAssertFalse(items.firstMatch.label.contains("Software Design"))
        capture("Reading history")
    }

    func testReadingRequiresSameTitleChoiceAndSeparatesUnits() {
        let app = launchDiary()
        let title = app.textFields["reading-title"]
        let position = app.textFields["reading-position"]
        let save = app.buttons["save-entry"]
        press(app.buttons["deck-reading"])
        press(app.buttons["reading-new"])
        press(title); title.typeText("Dune")
        press(position); position.typeText("86")
        press(app.buttons["百分比"])
        XCTAssertFalse((position.value as? String ?? "").contains("86"))
        press(position); position.typeText("27")
        press(app.buttons["页码"])
        XCTAssertEqual(position.value as? String, "86")
        press(save)
        press(app.buttons["reading-new"])
        press(title); title.typeText("Dune")
        press(save)
        press(app.alerts.buttons["好"])
        let match = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reading-match-'" )).firstMatch
        XCTAssertTrue(match.label.contains("86"))
        press(match)
        press(app.buttons["reading-change"])
        press(title); title.typeText("Dune")
        press(app.buttons["reading-confirm-new"])
        press(save)
        press(app.buttons["reading-library"])
        let books = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reading-book-'"))
        XCTAssertTrue(books.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(books.count, 2)
    }

    func testReadingCancelContinueReopenCorrectFinishAndReread() {
        let app = launchDiary()
        let history = app.buttons["reading-history"]
        let position = app.textFields["reading-position"]
        let save = app.buttons["save-entry"]
        press(app.buttons["deck-reading"])
        press(app.buttons["reading-new"])
        let title = app.textFields["reading-title"]
        press(title); title.typeText("Canceled")
        press(app.buttons["取消"])
        XCTAssertFalse(history.exists)
        press(app.buttons["reading-new"])
        press(title); title.typeText("Book A")
        press(position); position.typeText("86")
        press(save)
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        XCTAssertTrue(history.label.contains("86"))
        press(app.buttons["reading-continue"])
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        XCTAssertFalse((position.value as? String ?? "").contains("86"))
        press(position); position.typeText("104")
        press(save)
        XCTAssertTrue(rows(in: app, containing: "104").firstMatch.waitForExistence(timeout: 5))
        app.terminate(); app.launch()
        press(app.buttons["deck-reading"])
        press(history)
        let items = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reading-item-'"))
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(items.count, 2)
        press(items.element(boundBy: 0))
        let edit = app.buttons["edit-entry"]
        if !edit.waitForExistence(timeout: 3) || !edit.isHittable { app.swipeUp() }
        press(edit)
        let done = app.switches["reading-finished"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        press(save)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '已读完'")).firstMatch.waitForExistence(timeout: 5))
        press(app.navigationBars.buttons.element(boundBy: 0))
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(app.buttons["reading-record-book"].label, "重新读这本")
        press(app.navigationBars["阅读历史"].buttons["全部书籍"])
        press(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reading-book-'" )).firstMatch)
        press(app.buttons["reading-record-book"])
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '上次读到'" )).firstMatch.exists)
        press(save)
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        XCTAssertTrue(history.label.contains("还没有书签"))
        press(history)
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(items.count, 3)
    }

    func testSmallFingerMovementsOpenTheFrontCard() {
        let app = launchDiary()
        let card = app.buttons["deck-reading"]
        for distance: CGFloat in [6, -9] {
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = start.withOffset(CGVector(dx: distance, dy: 0))
            start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
            XCTAssertTrue(app.buttons["add-category-entry"].waitForExistence(timeout: 3))
            XCTAssertEqual(app.buttons["add-category-entry"].label, "记一条读书")
            press(app.buttons["close-deck-page"])
        }
    }

    func testPagingAndQuickAddHaveSeparateTargetsInBothOrientations() {
        let app = launchDiary()
        XCTAssertTrue(app.buttons["deck-reading"].waitForExistence(timeout: 5))
        assertDeckControlsSeparated(in: app)
        let device = XCUIDevice.shared
        defer { device.orientation = .portrait }
        device.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { element, _ in
            guard let frame = (element as? XCUIElement)?.frame else { return false }
            return frame.width > frame.height
        }, object: window)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
        assertDeckControlsSeparated(in: app)
        press(app.buttons["page-investment"])
        XCTAssertTrue(app.buttons["deck-investment"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["save-entry"].exists)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Deck landscape"; shot.lifetime = .keepAlways; add(shot)
        press(app.buttons["new-exercise"])
        XCTAssertTrue(app.buttons["save-entry"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["open-muscle-map"].exists)
        press(app.buttons["取消"])
        XCTAssertTrue(app.buttons["deck-investment"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["page-investment"].isSelected)
    }

    private func assertDeckControlsSeparated(in app: XCUIApplication) {
        let categories = ["reading", "exercise", "investment", "friends", "family"]
        let quickTargets = categories.map { app.buttons["new-\($0)"].frame }
        for category in categories {
            let dot = app.buttons["page-\(category)"]
            XCTAssertTrue(dot.isHittable)
            XCTAssertTrue(app.buttons["new-\(category)"].isHittable)
            XCTAssertFalse(quickTargets.contains { $0.intersects(dot.frame) }, "Overlap at \(category): \(dot.frame), \(quickTargets)")
        }
        let hint = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "左右滑都到下一张")).firstMatch
        XCTAssertTrue(hint.exists)
        XCTAssertFalse(quickTargets.contains { $0.intersects(hint.frame) })
    }

    func testHeldDragSnapsBackWithoutTurningPage() {
        let app = launchDiary()
        let card = app.buttons["deck-reading"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        let end = card.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        let short = card.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        // After the same hold, lifting short springs back; lifting past the threshold advances.
        start.press(forDuration: 0.1, thenDragTo: short, withVelocity: .default, thenHoldForDuration: 0.9)
        XCTAssertTrue(app.buttons["page-reading"].isSelected)
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.9)
        XCTAssertTrue(app.buttons["deck-exercise"].waitForExistence(timeout: 3))
    }

    func testDeckSwipesAndOpensFiveRecordPages() {
        let app = launchDiary()
        let categories = ["reading", "exercise", "investment", "friends", "family"]
        for (i, c) in categories.enumerated() {
            let card = app.buttons["deck-\(c)"]
            XCTAssertTrue(app.buttons["page-\(c)"].isSelected, "Top should be \(c)")
            if i == 0 { let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Deck browse"; shot.lifetime = .keepAlways; add(shot) }
            press(card)
            XCTAssertEqual(app.buttons["add-category-entry"].label, "记一条" + ["读书", "健身", "投资", "帮朋友", "陪家人"][i])
            if i == 0 {
                // Screenshots sample presentation frames, while AX exposes destination values immediately.
                RunLoop.current.run(until: Date().addingTimeInterval(0.65))
                let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Deck open"; shot.lifetime = .keepAlways; add(shot)
            }
            if c == "investment" {
                press(app.buttons["add-category-entry"])
                press(app.buttons["save-entry"])
                XCTAssertTrue(rows(in: app, containing: "投资").firstMatch.waitForExistence(timeout: 4))
            } else { XCTAssertFalse(rows(in: app, containing: "投资").firstMatch.exists) }
            press(app.buttons["close-deck-page"])
            if c == "investment" { XCTAssertTrue(card.label.contains("1 条")) }
            let start = card.coordinate(withNormalizedOffset: CGVector(dx: i.isMultiple(of: 2) ? 0.83 : 0.17, dy: 0.55))
            let end = card.coordinate(withNormalizedOffset: CGVector(dx: i.isMultiple(of: 2) ? 0.17 : 0.83, dy: 0.55))
            // Await the settled cover frame, not just the reinserted accessibility node.
            let stationary = app.buttons["page-\(c)"]
            XCTAssertTrue(stationary.waitForExistence(timeout: 3))
            start.press(forDuration: 0.12, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.05)
            let next = app.buttons["page-\(categories[(i + 1) % categories.count])"]
            let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: next)
            XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 3), .completed)
        }
        XCTAssertTrue(app.buttons["deck-reading"].waitForExistence(timeout: 4))
    }

    func testMuscleMapRespondsToDaySelectionAndAnatomicalTaps() {
        let app = launchDiary()
        XCTAssertFalse(app.buttons["open-muscle-map"].exists)
        press(app.buttons["new-exercise"])
        let note = noteField(in: app)
        press(note); note.typeText("Leg day")
        press(app.buttons["open-muscle-map"])
        let day = app.buttons["map-day-26"]
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        XCTAssertTrue(day.isSelected)
        press(app.buttons["map-female"])
        XCTAssertTrue(app.buttons["map-female"].isSelected)
        press(app.buttons["map-male"])
        let idle = XCTAttachment(screenshot: app.screenshot()); idle.name = "Muscle Map – March 26"; idle.lifetime = .keepAlways; add(idle)

        press(app.buttons["map-week"])
        XCTAssertTrue(app.buttons["map-week"].isSelected)
        press(day)
        // Use the actual drawing surface, not the detail model or its accessibility action.
        let figures = app.descendants(matching: .any)["map-figures"].firstMatch
        XCTAssertTrue(figures.exists)
        func tapAbs() { figures.coordinate(withNormalizedOffset: CGVector(dx: 0.1781, dy: 0.3490)).tap() }
        tapAbs()
        XCTAssertTrue(app.staticTexts["Cable Crunches"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Other Exercises for Abs"].exists)
        let detail = XCTAttachment(screenshot: app.screenshot()); detail.name = "Muscle Map – Abs"; detail.lifetime = .keepAlways; add(detail)
        app.staticTexts["Muscle Map"].tap()
        XCTAssertFalse(app.buttons["map-close-detail"].exists)
        press(app.buttons["map-day-22"])
        tapAbs()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "No exercises logged")).firstMatch.waitForExistence(timeout: 3))
        press(app.buttons["map-close-detail"])
        XCTAssertFalse(app.buttons["map-close-detail"].exists)
        press(app.buttons["关闭肌肉图谱演示"])
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertEqual(note.value as? String, "Leg day")
    }

    func testExerciseCanBeLoggedInTwoTapsWithoutTyping() {
        let app = launchDiary()
        let exerciseRows = rows(in: app, containing: "健身")
        let newExercise = app.buttons["new-exercise"]
        XCTAssertTrue(newExercise.waitForExistence(timeout: 5))
        XCTAssertEqual(exerciseRows.count, 0)

        press(newExercise)
        press(app.buttons["save-entry"])

        XCTAssertTrue(exerciseRows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(exerciseRows.count, 1)
    }
    #elseif os(macOS)
    func testCommandNOpensDefaultReadingEditor() {
        let app = launchDiary()
        XCTAssertTrue(app.buttons["new-entry"].waitForExistence(timeout: 5))
        let save = app.buttons["save-entry"]
        XCTAssertFalse(save.exists)

        app.typeKey("n", modifierFlags: .command)
        press(save)

        XCTAssertTrue(rows(in: app, containing: "读书").firstMatch.waitForExistence(timeout: 5))
    }
    #endif

    func testRelaunchOpensOriginalEntryWithSavedNote() {
        let app = launchDiary()
        let note = UUID().uuidString
        #if os(macOS)
        press(app.buttons["new-entry"])
        #else
        press(app.buttons["new-reading"])
        #endif
        let field = noteField(in: app)
        press(field)
        field.typeText(note)
        press(app.buttons["save-entry"])

        let savedRow = rows(in: app, containing: note).firstMatch
        XCTAssertTrue(savedRow.waitForExistence(timeout: 5), "Saved note did not appear in the timeline")
        let rowID = savedRow.identifier
        XCTAssertNotNil(UUID(uuidString: String(rowID.dropFirst("row-".count))))

        app.terminate()
        app.launch() // Same launch arguments: reopen this test's on-disk store.

        #if os(iOS)
        press(app.buttons["deck-reading"])
        #endif
        let original = app.buttons[rowID]
        XCTAssertTrue(original.waitForExistence(timeout: 5), "Original row missing after relaunch: \(rowID)")
        XCTAssertTrue(original.label.contains(note))
        press(original)
        press(app.buttons["edit-entry"])
        let reopenedField = noteField(in: app)
        XCTAssertTrue(reopenedField.waitForExistence(timeout: 5))
        XCTAssertEqual(reopenedField.value as? String, note, "Opened editor must contain the original note")
    }
}
