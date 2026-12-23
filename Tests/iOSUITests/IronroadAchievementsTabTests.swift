import XCTest

/// Idle Challenges opens achievements; its permanent Visitors board stays available.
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

    func testStrengthStandardsDoNotHaveASeparateSection() {
        let diary = app.descendants(matching: .any).matching(identifier: "notice-board.diary-row.barbell").firstMatch
        XCTAssertTrue(diary.waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "strength-standards").firstMatch.exists,
                       "Strength standards belong to ordinary diary tiers, not a separate block")
    }

    func testAllFiveStrengthStandardsRenderAsOrdinaryDiaryTasks() {
        let tasks = [
            ("barbell", "barbell.medium.standard-bench-100pc"),
            ("barbell", "barbell.medium.standard-squat-150pc"),
            ("barbell", "barbell.hard.standard-deadlift-200pc"),
            ("barbell", "barbell.elite.standard-overhead-100pc"),
            ("calisthenics", "calisthenics.hard.standard-pull-ups-10")
        ]
        for (diaryID, taskID) in tasks {
            app.terminate()
            // The existing review route uses the real catalogue, judge, store and
            // diary page. Its scroll target centres the row without fling gestures.
            app.launchEnvironment["IRONROAD_DIARY_REVIEW_PUSH_ID"] = diaryID
            app.launchEnvironment["IRONROAD_DIARY_REVIEW_SCROLL_ID"] = taskID
            app.launch()
            let page = app.descendants(matching: .any)
                .matching(identifier: "notice-board.diary-page.\(diaryID)").firstMatch
            let row = app.descendants(matching: .any)
                .matching(identifier: "notice-board.diary-task.\(taskID)").firstMatch
            XCTAssertTrue(page.waitForExistence(timeout: 30), "Expected the \(diaryID) diary")
            XCTAssertTrue(row.waitForExistence(timeout: 30), "Missing ordinary diary task \(taskID)")
            // Each look asks for five frames, and on a slowed Mac one of them can take ten seconds.
            let fullyVisible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                page.exists && row.exists && row.frame.height > 0
                    && page.frame.insetBy(dx: 0, dy: 8).contains(row.frame)
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [fullyVisible], timeout: 60), .completed,
                           "The whole task should be visible: \(taskID), row \(row.frame), page \(page.frame)")
            XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "strength-standards").firstMatch.exists)
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = taskID
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
    }

    private func attachScreen(_ name: String) {
        let screen = XCTAttachment(screenshot: app.screenshot())
        screen.name = name; screen.lifetime = .keepAlways; add(screen)
    }

    func testTheListShowsItsTotalAWaitingRewardAndWhatWasFinishedLast() throws {
        func first(_ prefix: String) -> XCUIElement {
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
        }
        let total = first("notice-board.achievements.total")
        XCTAssertTrue(total.waitForExistence(timeout: 10))
        XCTAssertNotNil(total.label.range(of: #"^\d+/\d+$"#, options: .regularExpression), "total: \(total.label)")
        XCTAssertTrue(first("notice-board.diary-reward-tag.").exists, "the sample's unclaimed reward should be tagged")
        attachScreen("Achievements list")

        let last = first("notice-board.last-finished.")
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        app.scrollViews.containing(.any, identifier: last.identifier).firstMatch.swipeUp()
        attachScreen("Achievements list, last finished")
        // "notice-board.last-finished.<diary>.<tier>.<task>"
        let diary = try XCTUnwrap(last.identifier.components(separatedBy: ".").dropFirst(2).first)
        last.tap()
        XCTAssertTrue(first("notice-board.diary-page.\(diary)").waitForExistence(timeout: 5),
                      "a finished task should open its diary, \(diary)")
    }

    func testTappingAchievementsReturnsFromADiaryPageToTheList() {
        let row = app.descendants(matching: .any).matching(identifier: "notice-board.diary-row.barbell").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the Barbell diary row should be listed")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "notice-board.tab-switch").firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "event.quiet").firstMatch.exists)
        XCTAssertTrue(app.buttons["notice-board.tab-switch.visitor"].exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "phone.navigation.quests.visitor-dot").firstMatch.exists)
        row.tap()

        let page = app.descendants(matching: .any).matching(identifier: "notice-board.diary-page.barbell").firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 5), "tapping the row should open the Barbell diary page")
        XCTAssertFalse(
            app.descendants(matching: .any).matching(identifier: "notice-board.diary-page.back").firstMatch.exists,
            "the diary page has no back button of its own"
        )

        app.buttons["notice-board.tab-switch.achievements"].tap()

        XCTAssertTrue(row.waitForExistence(timeout: 5), "tapping Achievements should return to the diary list")
        XCTAssertFalse(page.exists, "the diary page should be closed")
    }
}


/// Actual taps traverse PhoneRootScreen's arrival/accept/farewell actions. The
/// DEBUG fixture only seeds the real store's cache; the shell owns transitions.
@MainActor
final class IronroadVisitorLifecycleUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ mode: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-visitor-qualification"]
        app.launchEnvironment["IRONROAD_VISITOR_QUALIFICATION"] = mode
        app.launch()
    }

    override func tearDownWithError() throws {
        // `hasSucceeded` is not final until the run stops, after tearDown.
        if (testRun?.totalFailureCount ?? 0) > 0, let app, app.state == .runningForeground {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.lifetime = .keepAlways; add(shot)
            let tree = XCTAttachment(string: app.debugDescription)
            tree.lifetime = .keepAlways; add(tree)
        }
        app?.terminate()
        app = nil
    }

    func testArrivalAcceptanceSelectsVisitorAndManualReturnRetainsIt() {
        launch("arrival")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.arrival").firstMatch.waitForExistence(timeout: 12))
        app.buttons["event.continue"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.challenge").firstMatch.waitForExistence(timeout: 5))
        app.buttons["event.continue"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.board").firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "phone.navigation.quests.visitor-dot").firstMatch.exists)
        app.buttons["phone.navigation.skills"].tap()
        app.buttons["phone.navigation.quests"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.board").firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "event.quiet").firstMatch.exists)
    }

    func testSelectedVisitorExpiresToFarewellAndReturnsToPermanentBareBoard() {
        launch("expiry")
        let visitor = app.buttons["notice-board.tab-switch.visitor"]
        XCTAssertTrue(visitor.waitForExistence(timeout: 10))
        visitor.tap()
        let board = app.descendants(matching: .any).matching(identifier: "event.board").firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        let farewell = app.descendants(matching: .any).matching(identifier: "event.farewell").firstMatch
        XCTAssertTrue(farewell.waitForExistence(timeout: 22))
        tapVisibleContinue()
        XCTAssertTrue(farewell.waitForNonExistence(timeout: 5))
        XCTAssertTrue(visitor.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "phone.navigation.quests.visitor-dot").firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.quiet").firstMatch.waitForExistence(timeout: 5))
    }

    func testExpiredGrantedRewardOpensFarewellAndReturnLeavesPermanentBoard() {
        launch("farewell")
        let visitor = app.buttons["notice-board.tab-switch.visitor"]
        XCTAssertTrue(visitor.waitForExistence(timeout: 10))
        visitor.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.board").firstMatch.waitForExistence(timeout: 5))
        app.buttons["event.continue"].tap()
        let farewell = app.descendants(matching: .any).matching(identifier: "event.farewell").firstMatch
        XCTAssertTrue(farewell.waitForExistence(timeout: 5))
        tapVisibleContinue()
        XCTAssertTrue(farewell.waitForNonExistence(timeout: 5))
        XCTAssertTrue(visitor.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.quiet").firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "phone.navigation.quests.visitor-dot").firstMatch.exists)
    }

    func testGenericBoardsStampDepartureAndBareStateHaveTheirOwnFacts() {
        for mode in ["roadwarden-board", "quarryman", "stamp", "departure", "bare"] {
            launch(mode)
            if mode == "departure" {
                XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.farewell").firstMatch.waitForExistence(timeout: 10))
                XCTAssertFalse(app.buttons["event.open-casket"].exists)
            } else {
                let visitor = app.buttons["notice-board.tab-switch.visitor"]
                XCTAssertTrue(visitor.waitForExistence(timeout: 10))
                visitor.tap()
                let expected = mode == "bare" ? "event.quiet" : "event.board"
                XCTAssertTrue(app.descendants(matching: .any).matching(identifier: expected).firstMatch.waitForExistence(timeout: 5))
                if mode == "stamp" {
                    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.complete-stamp").firstMatch.exists)
                    XCTAssertFalse(app.staticTexts["0 / 5 km"].exists,
                        "A granted Health reward without retained distance must not claim a measured zero")
                }
                if mode == "quarryman" {
                    XCTAssertTrue(app.staticTexts["The Quarryman"].exists)
                    XCTAssertTrue(app.staticTexts["3 / 5 efforts"].exists)
                    XCTAssertFalse(app.staticTexts["Best outing"].exists)
                }
                if mode == "bare" {
                    XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "phone.navigation.quests.visitor-dot").firstMatch.exists)
                }
            }
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "visitors-\(mode)"; shot.lifetime = .keepAlways; add(shot)
            app.terminate()
        }
    }


    func testDiaryAndVisitorArrivalsShareThePresenterWithoutLosingEither() {
        launch("diary-overlap")
        let diary = app.descendants(matching: .any).matching(identifier: "phone.diary.celebration").firstMatch
        let arrival = app.descendants(matching: .any).matching(identifier: "event.arrival").firstMatch
        let first = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in diary.exists || arrival.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [first], timeout: 12), .completed)
        var sawDiary = false
        if diary.exists {
            sawDiary = true
            let before = XCTAttachment(string: app.debugDescription)
            before.name = "overlap-diary-before-close"; before.lifetime = .keepAlways; add(before)
            app.buttons["phone.diary.celebration.close"].tap()
            XCTAssertTrue(diary.waitForNonExistence(timeout: 5))
        }
        XCTAssertTrue(arrival.waitForExistence(timeout: 10), "A diary dismissal must release the queued visitor")
        app.buttons["event.continue"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.challenge").firstMatch.waitForExistence(timeout: 5))
        app.buttons["event.continue"].tap()
        if !sawDiary {
            XCTAssertTrue(diary.waitForExistence(timeout: 10), "Accepting the visitor must release the queued diary")
            let before = XCTAttachment(string: app.debugDescription)
            before.name = "overlap-diary-before-close"; before.lifetime = .keepAlways; add(before)
            app.buttons["phone.diary.celebration.close"].tap()
            XCTAssertTrue(diary.waitForNonExistence(timeout: 5))
        }
        XCTAssertTrue(app.buttons["notice-board.tab-switch.visitor"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.board").firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["notice-board.tab-switch.visitor"].isHittable)
    }


    private func tapVisibleContinue(file: StaticString = #filePath, line: UInt = #line) {
        let visible = app.buttons.matching(identifier: "event.continue").allElementsBoundByIndex.filter(\.isHittable)
        XCTAssertEqual(visible.count, 1, "Only the foreground encounter action should receive taps", file: file, line: line)
        visible.first?.tap()
    }

}
