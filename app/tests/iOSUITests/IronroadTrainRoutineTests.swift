import XCTest

/// One routine, changed on its own page and started from it, as a player does
/// at the gym. The routine and the server's answers are the app's own fixture.
@MainActor
final class IronroadTrainRoutineTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws { continueAfterFailure = false }

    override func tearDownWithError() throws {
        guard let app else { return }
        if (testRun?.totalFailureCount ?? 0) > 0 {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Failed interaction"; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .portrait }
    }

    private func photograph(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func tap(_ identifier: String, line: UInt = #line) {
        let button = app.buttons[identifier].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 20), identifier, line: line)
        button.tap()
    }

    private func wait(_ words: String, line: UInt = #line, until isTrue: @escaping @MainActor () -> Bool) {
        let isThere = expectation(for: NSPredicate { _, _ in MainActor.assumeIsolated { isTrue() } }, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [isThere], timeout: 10), .completed, words, line: line)
    }

    private var rows: XCUIElementQuery { app.buttons.matching(identifier: "train.routine.exercise") }
    private var weight: XCUIElement { app.buttons["train.weight"].firstMatch }

    func testFindRoutineAndStartFromTrain() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "The iPad keeps its search in the column")
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-home-first", "--ironroad-train-fixture", "--ironroad-train-records-runs"]
        app.launch()
        XCTAssertTrue(element("phone.home.screen").waitForExistence(timeout: 20))
        photograph("Home frame")
        tap("phone.navigation.train")
        let start = app.buttons["chooser.press"].firstMatch
        let field = app.textFields["chooser.search"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        photograph("Train list")
        tap("chooser.find")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("nothinghere")
        XCTAssertTrue(element("chooser.none").waitForExistence(timeout: 5))
        tap("chooser.cancel")
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        tap("chooser.row.routine.push-a")
        XCTAssertFalse(start.isEnabled, "Cancel lost the original selection")

        tap("chooser.find")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("pull")
        let match = app.buttons["chooser.row.routine.pull-b"].firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 5))
        photograph("Routine search")
        match.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        XCTAssertTrue(match.isHittable, "The match should be in sight in its folder")
        XCTAssertTrue(start.isEnabled)
        photograph("Train selection")
        tap("chooser.press")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10))
    }

    func testARoutineIsChangedAndStarted() {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        if isPad { XCUIDevice.shared.orientation = .landscapeLeft }
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-train-fixture"]
        app.launch()
        if !element("train.page").exists { tap("phone.navigation.train") }
        // Ticked from the first, so its folder is open wherever it goes.
        let row = app.buttons["chooser.open.routine.push-a"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
        XCTAssertTrue(element("train.routine-page").waitForExistence(timeout: 10), "A tap on its arrow did not open its page")
        let count = rows.count
        XCTAssertGreaterThan(count, 2)
        photograph("Page")

        // Still Hevy's: into a folder of its own, out of the list, and back.
        tap("train.routine.move")
        tap("train.folder.new")
        let folder = app.textFields["train.folder.name"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        folder.tap()
        folder.typeText("Deload")
        photograph("Folders")
        tap("train.folder.move")
        let notice = app.staticTexts["train.routine.notice"].firstMatch
        wait("It did not say where the routine went") { notice.exists && notice.label.contains("Deload") }
        // It lies over Delete until it goes.
        XCTAssertTrue(notice.waitForNonExistence(timeout: 10), "It still says where the routine went")
        tap("train.routine.delete")
        XCTAssertTrue(element("train.routine-page").waitForNonExistence(timeout: 10), "One of Hevy's was not deleted")
        XCTAssertTrue(row.waitForNonExistence(timeout: 10), "It is still in the list")
        tap("train.routine.undo")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Undo did not bring Hevy's back")
        photograph("Undone")

        // Held and dragged onto the first of the folders that lie over the list.
        let heading = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chooser.folder.'")).firstMatch
        let first = heading.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        app.buttons["chooser.row.routine.push-a"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.8, thenDragTo: first, withVelocity: .slow, thenHoldForDuration: 0.5)
        wait("Dragging it to a folder did not move it") { notice.exists && notice.label.hasPrefix("Moved to") && !notice.label.contains("Deload") }
        photograph("Dragged")
        row.tap()
        XCTAssertTrue(element("train.routine-page").waitForExistence(timeout: 10))

        // The weight of a set. It is this player's own version from here on.
        rows.element(boundBy: 0).tap()
        XCTAssertTrue(weight.waitForExistence(timeout: 10))
        let before = weight.label
        photograph("Sets")
        weight.tap()
        tap("train.weight.more")
        wait("The weight stayed \(before)") { self.weight.label != before }
        photograph("Weight")
        element("train.panel.scrim").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        XCTAssertTrue(app.buttons["train.weight.more"].firstMatch.waitForNonExistence(timeout: 10), "A tap above did not close the weight")
        let after = weight.label

        // One out, and back again.
        tap("train.routine.remove")
        wait("It is still there") { self.rows.count == count - 1 }
        photograph("Removed")
        tap("train.routine.undo")
        wait("Undo brought nothing back") { self.rows.count == count }

        // Left and opened again, the change is there.
        tap("train.routine.back")
        XCTAssertTrue(element("train.routine-page").waitForNonExistence(timeout: 10))
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        photograph("Left")
        row.tap()
        rows.element(boundBy: 0).tap()
        XCTAssertTrue(weight.waitForExistence(timeout: 10))
        XCTAssertEqual(weight.label, after)
        if !isPad { tap("train.routine.shut") }
        tap("train.start")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10), "START did not open the workout")
        photograph("Started")
    }
}
