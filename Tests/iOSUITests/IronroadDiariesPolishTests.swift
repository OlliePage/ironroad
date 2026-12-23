import XCTest

/// it-diaries-polish: the Achievements list's OSRS-style bars, a part-done
/// counting task's "Counted:" list, and the Log tab Lifts list's diary
/// mark plus a lift's "Counts towards" list. Runs on the real shell/screens
/// seeded with the fixed review book (`DiarySamples`), the same pattern
/// `IronroadAchievementsTabTests` uses.
@MainActor
final class IronroadDiariesPolishTests: XCTestCase {
    private var app: XCUIApplication!

    override func tearDownWithError() throws {
        // `hasSucceeded` is not final until the run stops, after tearDown.
        if (testRun?.totalFailureCount ?? 0) > 0 {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Failed interaction"; shot.lifetime = .keepAlways; add(shot)
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Failed interaction hierarchy"; tree.lifetime = .keepAlways; add(tree)
        }
        app.terminate()
        app = nil
    }

    /// A diary row shows the diary's name and its overall done/total count.
    func testAchievementsRowShowsItsNameAndCount() {
        app = XCUIApplication()
        app.launchArguments = [
            "--ironroad-ui-smoke", "--ironroad-diaries-review-shell", "--ironroad-diaries-review-achievements"
        ]
        app.launch()

        let row = app.descendants(matching: .any).matching(identifier: "notice-board.diary-row.barbell").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the Barbell diary row should be listed")
        XCTAssertTrue(app.staticTexts["Barbell"].exists, "the row should name the diary")
        // The heading's total has the same form, so it is left out.
        let counts = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@ AND identifier != %@",
                                                          "[0-9]+/[0-9]+", "notice-board.achievements.total"))
        XCTAssertGreaterThan(counts.count, 0, "the row should carry the overall done/total count")
    }

    /// Opens the review book on one diary page, scrolled to a task. Reached
    /// the way `IronroadAchievementsTabTests` reaches a diary page: the full
    /// shell, pushed straight to the diary.
    private func showTask(_ id: String, in diary: String) -> XCUIElement {
        app = XCUIApplication()
        app.launchArguments = [
            "--ironroad-ui-smoke", "--ironroad-diaries-review-shell", "--ironroad-diaries-review-achievements"
        ]
        app.launchEnvironment = ["IRONROAD_DIARY_REVIEW_PUSH_ID": diary, "IRONROAD_DIARY_REVIEW_SCROLL_ID": id]
        app.launch()

        let row = app.descendants(matching: .any).matching(identifier: "notice-board.diary-task.\(id)").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(id) should be on the \(diary) page")
        return row
    }

    private var sheet: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "notice-board.diary-sheet").firstMatch
    }

    private func openTask(_ id: String, in diary: String) {
        showTask(id, in: diary).tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "tapping an open task should open its sheet")
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    /// A part-done counting task ("Log four different single-arm or
    /// single-leg lifts") lists on its sheet which lifts already count, so
    /// the player knows which ones not to bother with.
    func testPartDoneCountingTaskListsWhatAlreadyCounts() {
        openTask("dumbbell.medium.four-one-side", in: "dumbbell")
        capture("diary-sheet-counting-task")
        let counted = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Counted:")).firstMatch
        XCTAssertTrue(counted.exists, "the sheet should show what already counts")
        XCTAssertTrue(counted.label.contains("Dumbbell Row"), "the counted list should name the lifts already logged: \(counted.label)")
    }

    /// TestFlight AKSrT0o4n0Z_iKlVtxNlBf0: a task's sheet opens on a set that
    /// would earn it, and stepping the repetitions works the weight out again.
    func testAWeightTaskShowsASetThatWouldEarnItAndStepsIt() {
        openTask("barbell.hard.bench-150pc", in: "barbell")
        let example = app.staticTexts["notice-board.diary-sheet.example"]
        XCTAssertTrue(example.exists)
        let opening = example.label
        XCTAssertTrue(opening.contains("kg × 5"), opening)
        capture("diary-sheet-weight-task")

        app.buttons["notice-board.diary-sheet.more.1"].tap()
        XCTAssertTrue(example.label.contains("× 6"), example.label)
        XCTAssertNotEqual(example.label.components(separatedBy: " kg").first, opening.components(separatedBy: " kg").first,
                          "one more repetition should need less weight")
        capture("diary-sheet-weight-task-stepped")
    }

    /// The number of weeks in a row is the task's own, so only the minutes
    /// can be stepped.
    func testANumberThatCannotMoveHasNoButtons() {
        openTask("mobility.medium.six-weeks", in: "mobility")
        let example = app.staticTexts["notice-board.diary-sheet.example"]
        XCTAssertTrue(example.exists)
        XCTAssertTrue(example.label.contains("6 weeks in a row"), example.label)
        capture("diary-sheet-fixed-number")
        XCTAssertTrue(app.buttons["notice-board.diary-sheet.more.0"].exists, "the minutes can be stepped")
        XCTAssertFalse(app.buttons["notice-board.diary-sheet.less.1"].exists, "the weeks cannot")
        XCTAssertFalse(app.buttons["notice-board.diary-sheet.more.1"].exists, "the weeks cannot")
    }

    /// An unticked task's row swipes aside to offer Restore. The tap that
    /// closes it again must not open the sheet as well.
    func testClosingASwipedRowDoesNotOpenItsSheet() {
        let row = showTask("barbell.medium.deadlift-125pc-x5", in: "barbell")
        func point(_ x: CGFloat) -> XCUICoordinate { row.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)) }
        point(0.35).press(forDuration: 0.05, thenDragTo: point(0.8))
        capture("diary-row-swiped-open")
        point(0.7).tap()
        XCTAssertFalse(sheet.waitForExistence(timeout: 2), "this tap should only close the row")
        point(0.7).tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "a closed row should open its sheet")
    }

    /// The Log tab's Lifts list marks a row where training it would advance
    /// an open diary task.
    func testLiftsListMarksARowThatAdvancesAnOpenTask() {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-diaries-review-lifts"]
        app.launch()

        let mark = app.descendants(matching: .any).matching(identifier: "phone.log.lifts.lift.diary-mark").firstMatch.firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 10), "a lift that advances an open diary task should be marked")
    }

    func testLiftBackReturnsToParentListAfterOneTap() {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-diaries-review-lifts"]
        app.launch()

        // List propagates the enclosing section identifier to its controls;
        // use the single search field and the rows' visible lift names.
        let search = app.textFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        let rows = app.buttons.matching(identifier: "phone.log.lifts")
        XCTAssertGreaterThan(rows.count, 2, "Multiple sibling links must be present to catch stacked pushes")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Squat,")).firstMatch.tap()

        let back = app.buttons["phone.panel.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "phone.lift.squat.record").firstMatch.exists,
                      "Only the tapped lift should open")
        back.tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5), "One Back must return to the parent list, not a sibling lift")
        XCTAssertTrue(search.isHittable)
        XCTAssertFalse(back.exists)

        // Opening a different lift must not retain the previous selection.
        search.tap()
        search.typeText("Bench")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Bench Press,")).firstMatch.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "phone.lift.bench press.record").firstMatch.exists)
        back.tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertEqual(search.value as? String, "Bench", "Back must preserve the parent search")
        XCTAssertFalse(back.exists)
    }

    /// Tapping through to a marked lift's record page shows "Counts
    /// towards": the diary, tier and task text it would advance. Bench
    /// Press: still open threshold tasks at higher tiers advance it
    /// unrelated to the lift-key counting fix (28 Sep 2026), so it stays a
    /// reliably-marked lift in the review sample.
    func testMarkedLiftShowsACountsTowardsList() {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-diaries-review-lifts"]
        app.launchEnvironment = ["IRONROAD_LIFTS_REVIEW_PUSH_KEY": "bench press"]
        app.launch()

        let countsTowards = app.descendants(matching: .any).matching(identifier: "phone.lift.bench press.counts-towards").firstMatch
        XCTAssertTrue(countsTowards.waitForExistence(timeout: 10),
                      "pushing straight to the marked lift should show its Counts towards list")

        let row = app.descendants(matching: .any).matching(identifier: "phone.lift.bench press.counts-towards.barbell.hard.bench-150pc").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the advancing task's own row should be in the list")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Barbell")).firstMatch.exists,
                      "the row should name the diary")
    }
}
