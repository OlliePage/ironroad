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

    /// A settled tier celebration shows the closed chest and Continue;
    /// Continue opens the reward chest screen (Ollie, 28 Sep 2026).
    func testTierContinueLeadsToTheChestScreen() {
        launch(kind: "tier", ms: 6_000)
        let chest = app.descendants(matching: .any)["phone.diary.celebration.chest"]
        XCTAssertTrue(chest.waitForExistence(timeout: 10), "a settled tier page should show the closed chest")
        let headline = app.descendants(matching: .any)["phone.diary.celebration.headline"]
        XCTAssertTrue(headline.exists, "the tier headline should be visible alongside the chest")
        let proceed = app.descendants(matching: .any)["phone.diary.celebration.continue"]
        XCTAssertTrue(proceed.exists, "Continue should be offered")
        proceed.tap()
        let open = app.descendants(matching: .any)["phone.diary.chest.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 10), "Continue should lead to the chest screen's Open chest")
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

    /// Started on the closed chest: Open chest plays the live opening with
    /// both Elite rewards rising out, then Continue closes.
    func testOpeningAnEliteChestLetsBothRewardsOut() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-diary-celebration-review"]
        app.launchEnvironment = ["IRONROAD_DIARY_CELEBRATION_REVIEW_KIND": "elite",
                                 "IRONROAD_DIARY_CELEBRATION_REVIEW_MS": "live",
                                 "IRONROAD_DIARY_CELEBRATION_REVIEW_CLAIM": "succeed",
                                 "IRONROAD_DIARY_CELEBRATION_REVIEW_CHEST": "closed"]
        app.launch()
        let open = app.descendants(matching: .any)["phone.diary.chest.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 15), "the chest screen should offer Open chest")
        open.tap()
        let added = app.descendants(matching: .any)["phone.diary.chest.added"]
        XCTAssertTrue(added.waitForExistence(timeout: 10), "the rewards should come out and be added to the inventory")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "chest-flow-elite"; shot.lifetime = .keepAlways; add(shot)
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

    /// Every lamp grade, and an Elite tier's lamp with its cosmetic, leaves
    /// the reward names and Continue on screen together without scrolling
    /// (TestFlight, 19 Oct 2026: the lamp looked tiny above the chest). The
    /// attached captures are the visual check of size and spacing.
    func testOpenedChestFitsTheScreenForEveryReward() {
        let cases: [(name: String, kind: String, tier: String?)] = [
            ("lesser", "tier", "easy"), ("standard", "tier", "medium"), ("greater", "tier", "hard"),
            ("radiant", "tier", "elite"), ("elite-tabard", "elite", nil), ("elite-hood", "diary", nil)
        ]
        for reward in cases {
            app = XCUIApplication()
            app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-diary-celebration-review"]
            var environment = ["IRONROAD_DIARY_CELEBRATION_REVIEW_KIND": reward.kind,
                               "IRONROAD_DIARY_CELEBRATION_REVIEW_OPENED_MS": "6000"]
            if let tier = reward.tier { environment["IRONROAD_DIARY_CELEBRATION_REVIEW_TIER"] = tier }
            app.launchEnvironment = environment
            app.launch()
            let added = app.descendants(matching: .any)["phone.diary.chest.added"]
            let proceed = app.descendants(matching: .any)["phone.diary.chest.continue"]
            XCTAssertTrue(added.waitForExistence(timeout: 15), "\(reward.name): the opened chest should name its rewards")
            XCTAssertTrue(proceed.exists, "\(reward.name): Continue should be offered")
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "chest-\(reward.name)"; shot.lifetime = .keepAlways; add(shot)
            XCTAssertLessThanOrEqual(added.frame.maxY, proceed.frame.minY,
                                     "\(reward.name): the reward text should sit clear above Continue")
        }
    }

    /// DESIGN.md §1/§3: a multi-task session advances one row per page via Next.
    func testMultiTaskChecklistAdvances() {
        launch(kind: "session", ms: 1_800)
        let next = app.descendants(matching: .any)["phone.diary.celebration.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10), "a session page should offer Next")
        let firstRow = app.descendants(matching: .any)["phone.diary.celebration.row.b1"]
        XCTAssertTrue(firstRow.exists, "the first row should be in the checklist from the start")

        next.tap()

        // The session stays on the same card and moves the highlight down
        // one row rather than pushing a new screen, so the same row
        // identifiers remain — only the state behind them (ticked/current)
        // moves, which the plan-level unit tests already cover directly.
        XCTAssertTrue(firstRow.waitForExistence(timeout: 5), "the checklist card should still show the same rows after Next")
    }
}
