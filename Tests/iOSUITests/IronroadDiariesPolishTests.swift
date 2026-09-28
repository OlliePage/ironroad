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

    /// A diary row's whole VoiceOver sentence names the diary, its overall
    /// "N of M tasks" count and every tier's own standing — the row itself
    /// is one accessibility element now, in front of the new OSRS bar,
    /// rather than four separately-read tier markers.
    func testAchievementsRowSpeaksItsWholeStandingAsOneElement() {
        app = XCUIApplication()
        app.launchArguments = [
            "--ironroad-ui-smoke", "--ironroad-diaries-review-shell", "--ironroad-diaries-review-achievements"
        ]
        app.launch()

        let row = app.descendants(matching: .any)["notice-board.diary-row.barbell"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the Barbell diary row should be listed")
        XCTAssertTrue(row.label.contains("Barbell"), "the row's label should name the diary")
        XCTAssertTrue(row.label.contains(" of ") && row.label.contains(" tasks"),
                      "the row's label should carry the overall 'N of M tasks' count: \(row.label)")
        XCTAssertTrue(row.label.contains(";"), "the row's label should list each tier's own standing after the count")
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

        let task = app.descendants(matching: .any)["notice-board.diary-task.dumbbell.medium.four-one-side"]
        XCTAssertTrue(task.waitForExistence(timeout: 10), "the unilateral-lifts task should be on the Dumbbell page")
        XCTAssertTrue(task.label.contains("Counted:"), "the task should show what already counts: \(task.label)")
        XCTAssertTrue(task.label.contains("Dumbbell Row"), "the counted list should name the lifts already logged")
    }

    /// The Log tab's Lifts list marks a row where training it would advance
    /// an open diary task.
    func testLiftsListMarksARowThatAdvancesAnOpenTask() {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-diaries-review-lifts"]
        app.launch()

        let mark = app.descendants(matching: .any)["phone.log.lifts.lift.diary-mark"].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 10), "a lift that advances an open diary task should be marked")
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

        let countsTowards = app.descendants(matching: .any)["phone.lift.bench press.counts-towards"]
        XCTAssertTrue(countsTowards.waitForExistence(timeout: 10),
                      "pushing straight to the marked lift should show its Counts towards list")

        let row = app.descendants(matching: .any)["phone.lift.bench press.counts-towards.barbell.hard.bench-150pc"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the advancing task's own row should be in the list")
        XCTAssertTrue(row.label.contains("Barbell"), "the row should name the diary: \(row.label)")
    }
}
