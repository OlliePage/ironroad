import XCTest

/// Challenges › Achievements: a diary page has no back button of its own;
/// tapping the Achievements tab is the way back to the diary list (Ollie,
/// 28 Sep 2026). Runs on the real shell seeded with the fixed review book.
@MainActor
final class IronroadAchievementsTabTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = [
            "--ironroad-ui-smoke", "--ironroad-diaries-review-shell", "--ironroad-diaries-review-achievements"
        ]
        app.launch()
    }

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

    func testTappingAchievementsReturnsFromADiaryPageToTheList() {
        let row = app.descendants(matching: .any)["notice-board.diary-row.barbell"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the Barbell diary row should be listed")
        row.tap()

        let page = app.descendants(matching: .any)["notice-board.diary-page.barbell"]
        XCTAssertTrue(page.waitForExistence(timeout: 5), "tapping the row should open the Barbell diary page")
        XCTAssertFalse(
            app.descendants(matching: .any)["notice-board.diary-page.back"].exists,
            "the diary page has no back button of its own"
        )

        app.descendants(matching: .any)["notice-board.tab-switch.achievements"].firstMatch.tap()

        XCTAssertTrue(row.waitForExistence(timeout: 5), "tapping Achievements should return to the diary list")
        XCTAssertFalse(page.exists, "the diary page should be closed")
    }
}
