import XCTest

/// The diary celebration (nt-diary-celebration), driven through the
/// `--ironroad-diary-celebration-review` harness (`PhoneDiaryCelebrationReviewScreen`)
/// so each variant plays against fixed, no-network sample data.
@MainActor
final class PhoneDiaryCelebrationUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(kind: String, ms: Int? = nil) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-diary-celebration-review"]
        var environment = ["IRONROAD_DIARY_CELEBRATION_REVIEW_KIND": kind]
        if let ms { environment["IRONROAD_DIARY_CELEBRATION_REVIEW_MS"] = String(ms) }
        app.launchEnvironment = environment
        app.launch()
    }

    override func tearDownWithError() throws {
        // `hasSucceeded` is not final until the run stops, after tearDown.
        if (testRun?.totalFailureCount ?? 0) > 0 {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Failed interaction"; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
        app = nil
    }

    /// DESIGN.md §3: "The cross closes at any instant from 0 ms."
    func testCrossClosesImmediately() {
        launch(kind: "task", ms: 0)
        let close = app.descendants(matching: .any)["phone.diary.celebration.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10), "the close cross should be present from the first frame")
        close.tap()
        let chat = app.descendants(matching: .any)["phone.diary.celebration.chat"]
        XCTAssertFalse(chat.waitForExistence(timeout: 2), "the celebration should be gone as soon as the cross is tapped")
    }

    /// Opening the chest claims, lets the rewards out, then Continue closes.
    func testOpeningTheChestEndsOnContinue() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-diary-celebration-review"]
        app.launchEnvironment = ["IRONROAD_DIARY_CELEBRATION_REVIEW_KIND": "tier",
                                 "IRONROAD_DIARY_CELEBRATION_REVIEW_MS": "live",
                                 "IRONROAD_DIARY_CELEBRATION_REVIEW_CLAIM": "succeed"]
        app.launch()
        let proceed = app.descendants(matching: .any)["phone.diary.celebration.continue"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 15), "Continue should appear once the tier has played")
        // Continue is drawn before it answers, and `isHittable` calls it
        // covered when it is not. A tap before then only skips the opening.
        let open = app.descendants(matching: .any)["phone.diary.chest.open"]
        for _ in 0..<6 where proceed.exists && !open.exists {
            proceed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            _ = open.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(open.exists, "Continue should lead to the chest screen's Open chest")
        open.tap()
        let added = app.descendants(matching: .any)["phone.diary.chest.added"]
        XCTAssertTrue(added.waitForExistence(timeout: 10), "the rewards should come out and be added to the inventory")
        let close = app.descendants(matching: .any)["phone.diary.chest.continue"]
        XCTAssertTrue(close.exists)
        close.tap()
        XCTAssertFalse(close.waitForExistence(timeout: 3), "Continue should close the celebration")
    }

    /// Offline or failing: the chest stays shut, the waits-in-diary line
    /// shows, nothing comes out, and Continue closes (DESIGN.md §3).
    func testFailedClaimKeepsTheChestShut() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-diary-celebration-review"]
        app.launchEnvironment = ["IRONROAD_DIARY_CELEBRATION_REVIEW_KIND": "diary",
                                 "IRONROAD_DIARY_CELEBRATION_REVIEW_MS": "live",
                                 "IRONROAD_DIARY_CELEBRATION_REVIEW_CLAIM": "fail",
                                 "IRONROAD_DIARY_CELEBRATION_REVIEW_CHEST": "closed"]
        app.launch()
        let open = app.descendants(matching: .any)["phone.diary.chest.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 15), "the chest screen should offer Open chest")
        open.tap()
        let failed = app.descendants(matching: .any)["phone.diary.chest.failed"]
        XCTAssertTrue(failed.waitForExistence(timeout: 10), "a failed claim should show the waits-in-diary line")
        XCTAssertFalse(app.descendants(matching: .any)["phone.diary.chest.added"].exists, "nothing should come out")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "chest-flow-fail"; shot.lifetime = .keepAlways; add(shot)
        let close = app.descendants(matching: .any)["phone.diary.chest.continue"]
        XCTAssertTrue(close.exists)
        close.tap()
        XCTAssertFalse(close.waitForExistence(timeout: 3), "Continue should close the celebration")
    }

}
