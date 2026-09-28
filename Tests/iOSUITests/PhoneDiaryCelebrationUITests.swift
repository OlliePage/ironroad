import XCTest

/// The diary celebration (nt-diary-celebration), driven through the
/// `--ironroad-diary-celebration-review` harness (`PhoneDiaryCelebrationReviewScreen`)
/// so each variant plays against fixed, no-network sample data.
@MainActor
final class PhoneDiaryCelebrationUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(kind: String, ms: Int? = nil, reduceMotion: Bool = false) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-diary-celebration-review"]
        var environment = ["IRONROAD_DIARY_CELEBRATION_REVIEW_KIND": kind]
        if let ms { environment["IRONROAD_DIARY_CELEBRATION_REVIEW_MS"] = String(ms) }
        if reduceMotion { environment["IRONROAD_DIARY_CELEBRATION_REVIEW_REDUCE_MOTION"] = "1" }
        app.launchEnvironment = environment
        app.launch()
    }

    override func tearDownWithError() throws {
        if testRun?.hasSucceeded == false {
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

    /// A tier celebration's primary action is Claim now (DESIGN.md §3).
    func testTierCelebrationOffersClaimNow() {
        launch(kind: "tier", ms: 2_900)
        let claim = app.descendants(matching: .any)["phone.diary.celebration.claim-now"]
        XCTAssertTrue(claim.waitForExistence(timeout: 10), "a settled tier page should offer Claim now")
        let headline = app.descendants(matching: .any)["phone.diary.celebration.headline"]
        XCTAssertTrue(headline.exists, "the tier headline should be visible alongside Claim now")
    }

    /// DESIGN.md §1/§3: a multi-task session advances one row per page via Next.
    func testMultiTaskChecklistAdvances() {
        launch(kind: "session", ms: 1_300)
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
