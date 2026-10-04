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
        if testRun?.hasSucceeded == false {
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
        let counts = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+/[0-9]+"))
        XCTAssertGreaterThan(counts.count, 0, "the row should carry the overall done/total count")
    }

    /// A part-done counting task ("Log four different single-arm or
    /// single-leg lifts") lists which lifts already count, so the player
    /// knows which ones not to bother with. Reached the same way
    /// `IronroadAchievementsTabTests` reaches a diary page: the full shell,
    /// pushed straight to the Dumbbell diary and scrolled to the task.
    func testPartDoneCountingTaskListsWhatAlreadyCounts() {
        app = XCUIApplication()
        app.launchArguments = [
            "--ironroad-ui-smoke", "--ironroad-diaries-review-shell", "--ironroad-diaries-review-achievements"
        ]
        app.launchEnvironment = [
            "IRONROAD_DIARY_REVIEW_PUSH_ID": "dumbbell",
            "IRONROAD_DIARY_REVIEW_SCROLL_ID": "dumbbell.medium.four-one-side"
        ]
        app.launch()

        let task = app.descendants(matching: .any).matching(identifier: "notice-board.diary-task.dumbbell.medium.four-one-side").firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 10), "the unilateral-lifts task should be on the Dumbbell page")
        let counted = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Counted:")).firstMatch
        XCTAssertTrue(counted.exists, "the task should show what already counts")
        XCTAssertTrue(counted.label.contains("Dumbbell Row"), "the counted list should name the lifts already logged: \(counted.label)")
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
